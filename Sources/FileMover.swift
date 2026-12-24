import Foundation

enum FileMoveError: LocalizedError, Equatable {
    case cancelled
    case sourceMissing
    case sourceIsVolume
    case sourceLocked
    case sourceNotRemovable
    case destinationMissing
    case destinationInsideSource
    case replacementContainsSource
    case targetExists
    case originalNotRemoved(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: return "The move was cancelled."
        case .sourceMissing: return "The item no longer exists."
        case .sourceIsVolume: return "Whole drives can't be moved."
        case .sourceLocked: return "The item is locked. Unlock it in Finder's Get Info window first."
        case .sourceNotRemovable: return "You don't have permission to move the item out of its folder."
        case .destinationMissing: return "The destination folder no longer exists."
        case .destinationInsideSource: return "A folder can't be moved into itself."
        case .replacementContainsSource: return "The item to replace contains the item being moved."
        case .targetExists: return "An item with the same name already exists."
        case .originalNotRemoved(let reason): return "Copied, but the original couldn't be fully removed (\(reason))."
        }
    }
}

/// Moves one item at a time. It never deletes a source before its copy is complete and in place,
/// and never touches an existing item at the target before its replacement is ready.
struct FileMover {
    struct Outcome {
        /// Where the replaced item went, when there was one and the volume has a Trash.
        var trashedItem: URL?
        /// A problem that didn't stop the move but that the user should know about.
        var warning: String?
    }

    /// Copies even within one volume. Lets tests exercise the cross-volume path.
    var alwaysCopy = false

    private let fileManager = FileManager.default

    init(alwaysCopy: Bool = false) {
        self.alwaysCopy = alwaysCopy
    }

    // MARK: - Moving

    func move(
        from source: URL,
        to target: URL,
        replacing: Bool = false,
        isCancelled: @escaping () -> Bool = { false },
        progress: @escaping (Int64) -> Void = { _ in }
    ) throws -> Outcome {
        let folder = target.deletingLastPathComponent()
        try validate(source: source, target: target, folder: folder, replacing: replacing)

        let needsCopy = requiresCopy(from: source, to: folder)
        let targetExists = Self.itemExists(at: target)

        if !needsCopy && !targetExists {
            try fileManager.moveItem(at: source, to: target)
            return Outcome()
        }

        // A copy takes time, so find out now whether the source can be removed afterwards.
        if needsCopy && !fileManager.isWritableFile(atPath: source.deletingLastPathComponent().path) {
            throw FileMoveError.sourceNotRemovable
        }

        let staging = folder.appendingPathComponent(".onehop-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)

        var incoming = source
        if needsCopy {
            incoming = staging.appendingPathComponent("incoming")
            do {
                try Self.copy(from: source, to: incoming, isCancelled: isCancelled, progress: progress)
            } catch {
                Self.forceRemove(staging)
                throw error
            }
        }

        var outcome = Outcome()
        do {
            outcome = try place(incoming, at: target, replacing: replacing, staging: staging)
        } catch {
            cleanUp(staging)
            throw error
        }
        cleanUp(staging)

        if needsCopy {
            do {
                try fileManager.removeItem(at: source)
            } catch {
                throw FileMoveError.originalNotRemoved(error.localizedDescription)
            }
        }
        return outcome
    }

    private func validate(source: URL, target: URL, folder: URL, replacing: Bool) throws {
        guard let sourceID = Self.identity(of: source) else { throw FileMoveError.sourceMissing }
        guard Self.isDirectory(folder) else { throw FileMoveError.destinationMissing }

        let values = try? source.resourceValues(forKeys: [.isVolumeKey, .isUserImmutableKey])
        if values?.isVolume == true { throw FileMoveError.sourceIsVolume }
        if values?.isUserImmutable == true { throw FileMoveError.sourceLocked }

        if Self.ancestors(of: folder, include: sourceID) { throw FileMoveError.destinationInsideSource }

        if let targetID = Self.identity(of: target) {
            guard replacing else { throw FileMoveError.targetExists }
            if Self.ancestors(of: source.deletingLastPathComponent(), include: targetID) {
                throw FileMoveError.replacementContainsSource
            }
        }
    }

    /// Puts a ready item at the target. An existing item is set aside first and restored on failure.
    private func place(_ incoming: URL, at target: URL, replacing: Bool, staging: URL) throws -> Outcome {
        guard Self.itemExists(at: target) else {
            try fileManager.moveItem(at: incoming, to: target)
            return Outcome()
        }
        guard replacing else { throw FileMoveError.targetExists }

        // Keep the original name so that the item is recognisable in the Trash.
        let asideFolder = Self.asideFolder(in: staging)
        let aside = asideFolder.appendingPathComponent(target.lastPathComponent)
        try fileManager.createDirectory(at: asideFolder, withIntermediateDirectories: false)
        try fileManager.moveItem(at: target, to: aside)

        do {
            try fileManager.moveItem(at: incoming, to: target)
        } catch {
            try fileManager.moveItem(at: aside, to: target)
            throw error
        }

        return discardReplaced(aside, target: target)
    }

    private func discardReplaced(_ item: URL, target: URL) -> Outcome {
        do {
            var trashed: NSURL?
            try fileManager.trashItem(at: item, resultingItemURL: &trashed)
            return Outcome(trashedItem: trashed as URL?)
        } catch CocoaError.featureUnsupported {
            // This volume has no Trash. The replace prompt says that the item is deleted in that case.
            Self.forceRemove(item)
            return Outcome()
        } catch {
            let kept = Self.availableURL(for: target)
            do {
                try fileManager.moveItem(at: item, to: kept)
                return Outcome(warning: "The replaced item couldn't go to the Trash, so it was kept as “\(kept.lastPathComponent)”.")
            } catch {
                let folder = item.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
                return Outcome(warning: "The replaced item couldn't go to the Trash and is in the hidden folder “\(folder)”.")
            }
        }
    }

    private static func asideFolder(in staging: URL) -> URL {
        staging.appendingPathComponent("replaced", isDirectory: true)
    }

    /// Removes the staging folder unless it still holds a replaced item that couldn't go anywhere else.
    private func cleanUp(_ staging: URL) {
        let aside = try? fileManager.contentsOfDirectory(atPath: Self.asideFolder(in: staging).path)
        if aside?.isEmpty == false { return }
        Self.forceRemove(staging)
    }

    // MARK: - Copying

    private final class CopyContext {
        let isCancelled: () -> Bool
        let progress: (Int64) -> Void
        var finishedBytes: Int64 = 0
        var currentBytes: Int64 = 0
        var failure: Int32 = 0

        init(isCancelled: @escaping () -> Bool, progress: @escaping (Int64) -> Void) {
            self.isCancelled = isCancelled
            self.progress = progress
        }
    }

    /// Copies a file, folder or symlink with its metadata, extended attributes and access control lists.
    private static func copy(
        from source: URL,
        to target: URL,
        isCancelled: @escaping () -> Bool,
        progress: @escaping (Int64) -> Void
    ) throws {
        let context = CopyContext(isCancelled: isCancelled, progress: progress)
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }

        let callback: copyfile_callback_t = { what, stage, state, _, _, contextPointer in
            guard let contextPointer else { return COPYFILE_CONTINUE }
            let context = Unmanaged<CopyContext>.fromOpaque(contextPointer).takeUnretainedValue()

            if what == COPYFILE_RECURSE_ERROR || stage == COPYFILE_ERR {
                let code = errno
                // Some volumes can't store extended attributes. That shouldn't block the data.
                if what == COPYFILE_COPY_XATTR && code == ENOTSUP { return COPYFILE_CONTINUE }
                if context.failure == 0 { context.failure = code == 0 ? EIO : code }
                return COPYFILE_QUIT
            }
            if context.isCancelled() { return COPYFILE_QUIT }

            if what == COPYFILE_COPY_DATA {
                if stage == COPYFILE_PROGRESS {
                    var copied: off_t = 0
                    copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                    context.currentBytes = Int64(copied)
                    context.progress(context.finishedBytes + context.currentBytes)
                } else if stage == COPYFILE_FINISH {
                    var copied: off_t = 0
                    copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                    context.finishedBytes += max(Int64(copied), context.currentBytes)
                    context.currentBytes = 0
                    context.progress(context.finishedBytes)
                }
            }
            return COPYFILE_CONTINUE
        }

        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(context).toOpaque())

        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
        let result = withExtendedLifetime(context) {
            copyfile(source.path, target.path, state, flags)
        }
        let code = errno

        if context.failure != 0 { throw posixError(context.failure) }
        if isCancelled() { throw FileMoveError.cancelled }
        if result != 0 { throw posixError(code) }
    }

    private static func posixError(_ code: Int32) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
            NSLocalizedDescriptionKey: String(cString: strerror(code)) + ".",
        ])
    }

    /// Removes one of our own working copies, even if it contains locked or read-only items.
    private static func forceRemove(_ url: URL) {
        let fileManager = FileManager.default
        if (try? fileManager.removeItem(at: url)) != nil || !itemExists(at: url) { return }

        unlock(url)
        if let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let item as URL in enumerator { unlock(item) }
        }
        try? fileManager.removeItem(at: url)
    }

    private static func unlock(_ url: URL) {
        lchflags(url.path, 0)
        if isDirectory(url, followingSymlinks: false) { chmod(url.path, 0o700) }
    }

    // MARK: - Inspecting

    func requiresCopy(from source: URL, to folder: URL) -> Bool {
        if alwaysCopy { return true }
        guard let sourceID = Self.identity(of: source),
              let folderID = Self.identity(of: folder, followingSymlinks: true) else { return true }
        return sourceID.device != folderID.device
    }

    /// True when the item is already directly inside the folder, however the two paths are spelled.
    static func isItem(_ item: URL, alreadyIn folder: URL) -> Bool {
        guard let parent = identity(of: item.deletingLastPathComponent(), followingSymlinks: true) else { return false }
        return parent == identity(of: folder, followingSymlinks: true)
    }

    /// Unlike `FileManager.fileExists`, also true for a symlink whose target is missing.
    static func itemExists(at url: URL) -> Bool {
        identity(of: url) != nil
    }

    /// The bytes that a copy has to transfer.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        func fileSize(_ url: URL) -> Int64 {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return 0 }
            return Int64(values.fileSize ?? 0)
        }

        guard isDirectory(url, followingSymlinks: false),
              let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else {
            return fileSize(url)
        }
        var total: Int64 = 0
        for case let item as URL in enumerator { total += fileSize(item) }
        return total
    }

    /// Free space on the folder's volume, or nil when it isn't known.
    static func availableCapacity(at folder: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsLocalKey]
        guard let values = try? folder.resourceValues(forKeys: keys), values.volumeIsLocal != false else { return nil }
        // The "important usage" figure is 0 on volumes that don't support it, such as disk images.
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        if let available = values.volumeAvailableCapacity { return Int64(available) }
        return nil
    }

    /// The first free name in the style of Finder: "Report 2.pdf", "Report 3.pdf".
    static func availableURL(for url: URL) -> URL {
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        let isPlainFolder = values?.isDirectory == true && values?.isPackage != true

        let fileExtension = isPlainFolder ? "" : (name as NSString).pathExtension
        let base = fileExtension.isEmpty ? name : (name as NSString).deletingPathExtension

        var number = 2
        while true {
            let candidateName = fileExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(fileExtension)"
            let candidate = folder.appendingPathComponent(candidateName)
            if !itemExists(at: candidate) { return candidate }
            number += 1
        }
    }

    private struct FileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
    }

    private static func info(_ url: URL, followingSymlinks: Bool) -> stat? {
        var info = stat()
        let result = followingSymlinks ? stat(url.path, &info) : lstat(url.path, &info)
        return result == 0 ? info : nil
    }

    private static func identity(of url: URL, followingSymlinks: Bool = false) -> FileIdentity? {
        info(url, followingSymlinks: followingSymlinks).map { FileIdentity(device: $0.st_dev, inode: $0.st_ino) }
    }

    static func isDirectory(_ url: URL, followingSymlinks: Bool = true) -> Bool {
        info(url, followingSymlinks: followingSymlinks).map { $0.st_mode & S_IFMT == S_IFDIR } ?? false
    }

    /// Whether the folder itself, or any folder above it, is the given item.
    private static func ancestors(of folder: URL, include item: FileIdentity) -> Bool {
        guard let resolved = realpath(folder.path, nil) else { return false }
        defer { free(resolved) }
        var path = String(cString: resolved)
        while true {
            if identity(of: URL(fileURLWithPath: path)) == item { return true }
            if path == "/" || path.isEmpty { return false }
            path = (path as NSString).deletingLastPathComponent
        }
    }
}
