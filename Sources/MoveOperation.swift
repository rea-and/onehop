import Foundation

/// One item to move and the exact place it should end up.
struct PlannedMove {
    let source: URL
    let target: URL
    /// An item in the Trash to put back where `source` was. Used when undoing a replace.
    var restore: URL?
}

enum CollisionDecision {
    case keepBoth
    case replace
    case skip
    case cancel
}

struct CollisionResponse {
    var decision: CollisionDecision
    var applyToAll = false
}

struct MoveResult {
    /// The moves that take everything back to where it was.
    var undo: [PlannedMove] = []
    var movedCount = 0
    var skippedCount = 0
    var errors: [String] = []
    var wasCancelled = false
}

final class MoveOperation: Operation, @unchecked Sendable {
    let items: [PlannedMove]
    let title: String
    let isUndo: Bool

    /// Valid once the operation has finished.
    private(set) var result = MoveResult()
    /// Items that weren't moved. Lets an incomplete undo be tried again.
    private(set) var remaining: [PlannedMove]

    private let manager: OperationsManager
    private let mover: FileMover
    private let collisionHandler: (String) -> CollisionResponse
    private let availableCapacity: (URL) -> Int64?

    init(
        items: [PlannedMove],
        title: String,
        isUndo: Bool = false,
        manager: OperationsManager,
        mover: FileMover = FileMover(),
        availableCapacity: @escaping (URL) -> Int64? = FileMover.availableCapacity(at:),
        collisionHandler: @escaping (String) -> CollisionResponse
    ) {
        self.items = items
        self.remaining = items
        self.title = title
        self.isUndo = isUndo
        self.manager = manager
        self.mover = mover
        self.availableCapacity = availableCapacity
        self.collisionHandler = collisionHandler
        super.init()
    }

    static func plan(paths: [String], destination: URL) -> [PlannedMove] {
        paths.map { path in
            let source = URL(fileURLWithPath: path)
            return PlannedMove(source: source, target: destination.appendingPathComponent(source.lastPathComponent))
        }
    }

    override func main() {
        if isCancelled { return }

        let taskID = manager.startTask(title: title, totalFiles: items.count) { [weak self] in self?.cancel() }
        defer {
            manager.finishTask(id: taskID, summary: summary, errors: result.errors)
        }

        // Only copies take time and space. Moves within a volume are instant renames.
        let sizes = items.map { item -> Int64 in
            let folder = item.target.deletingLastPathComponent()
            guard !isCancelled, mover.requiresCopy(from: item.source, to: folder) else { return 0 }
            return FileMover.size(of: item.source)
        }
        let totalBytes = sizes.reduce(0, +)
        manager.setTotalBytes(id: taskID, totalBytes)

        if let problem = spaceProblem(sizes: sizes) {
            result.errors.append(problem)
            return
        }

        var completedBytes: Int64 = 0
        var decisionForAll: CollisionDecision?
        remaining = []

        for (index, item) in items.enumerated() {
            if isCancelled {
                result.wasCancelled = true
                remaining += items[index...]
                break
            }

            manager.updateTask(id: taskID, currentItem: item.source.lastPathComponent, completed: index, completedBytes: completedBytes)
            let baseBytes = completedBytes
            let wasMoved = move(item, decisionForAll: &decisionForAll) { [manager] bytes in
                manager.updateTaskProgress(id: taskID, completedBytes: baseBytes + bytes)
            }
            if !wasMoved { remaining.append(item) }
            completedBytes += sizes[index]
        }
    }

    /// Returns whether the item now is at its target, or a free name next to it.
    private func move(_ item: PlannedMove, decisionForAll: inout CollisionDecision?, progress: @escaping (Int64) -> Void) -> Bool {
        let name = item.source.lastPathComponent
        var target = item.target
        var replacing = false

        guard FileMover.itemExists(at: item.source) else {
            report(name, FileMoveError.sourceMissing)
            return false
        }

        if FileMover.itemExists(at: target) {
            // Selected inside the destination folder: it's already where it should be.
            if !isUndo && FileMover.isItem(item.source, alreadyIn: target.deletingLastPathComponent()) {
                result.skippedCount += 1
                return false
            }

            let decision: CollisionDecision
            if let decisionForAll {
                decision = decisionForAll
            } else {
                let response = collisionHandler(target.lastPathComponent)
                if response.applyToAll { decisionForAll = response.decision }
                decision = response.decision
            }

            switch decision {
            case .keepBoth: target = FileMover.availableURL(for: target)
            case .replace: replacing = true
            case .skip:
                result.skippedCount += 1
                return false
            case .cancel:
                cancel()
                result.wasCancelled = true
                return false
            }
        }

        do {
            let outcome = try mover.move(from: item.source, to: target, replacing: replacing, isCancelled: { [weak self] in
                self?.isCancelled ?? true
            }, progress: progress)
            result.movedCount += 1
            result.undo.append(PlannedMove(source: target, target: item.source, restore: outcome.trashedItem))
            if let warning = outcome.warning { result.errors.append("\(name): \(warning)") }
            putBack(item)
            return true
        } catch FileMoveError.cancelled {
            result.wasCancelled = true
        } catch {
            report(name, error)
        }
        return false
    }

    private func putBack(_ item: PlannedMove) {
        guard let trashed = item.restore else { return }
        do {
            try FileManager.default.moveItem(at: trashed, to: item.source)
        } catch {
            result.errors.append("\(item.source.lastPathComponent): the replaced item couldn't be put back and is still in the Trash.")
        }
    }

    private func report(_ name: String, _ error: Error) {
        result.errors.append("\(name): \(error.localizedDescription)")
    }

    private func spaceProblem(sizes: [Int64]) -> String? {
        let folders = Dictionary(grouping: zip(items, sizes), by: { $0.0.target.deletingLastPathComponent() })
        for (folder, entries) in folders {
            let required = entries.reduce(Int64(0)) { $0 + $1.1 }
            guard required > 0, let available = availableCapacity(folder), available < required else { continue }
            let format = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
            return "Not enough free space in “\(folder.lastPathComponent)”. Needed: \(format(required)). Available: \(format(available))."
        }
        return nil
    }

    private var summary: String {
        var parts: [String] = []
        if result.wasCancelled { parts.append("Cancelled") }
        parts.append("\(result.movedCount) of \(items.count) \(isUndo ? "moved back" : "moved")")
        if result.skippedCount > 0 { parts.append("\(result.skippedCount) skipped") }
        return parts.joined(separator: ", ")
    }
}
