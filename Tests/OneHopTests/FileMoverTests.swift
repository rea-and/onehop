import XCTest
@testable import OneHop

final class FileMoverTests: FileTestCase {
    /// Runs the body for both the rename path and the copy path.
    private func forBothPaths(_ body: (FileMover) throws -> Void) throws {
        for mover in [FileMover(), FileMover(alwaysCopy: true)] {
            try body(mover)
            for folder in [src!, dest!] {
                for name in try names(in: folder) { try FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
            }
        }
    }

    private func assertThrows(_ expected: FileMoveError, _ body: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? FileMoveError, expected, line: line) }
    }

    func testMovesFileFolderAndNamesWithSpaces() throws {
        try forBothPaths { mover in
            try write("a", to: src.appendingPathComponent(" n "))
            try write("b", to: src.appendingPathComponent("folder/deep/b.txt"))
            for name in [" n ", "folder"] {
                _ = try mover.move(from: src.appendingPathComponent(name), to: dest.appendingPathComponent(name))
            }
            XCTAssertEqual(try names(in: src), [])
            XCTAssertEqual(try names(in: dest), [" n ", "folder"])
            XCTAssertEqual(read(dest.appendingPathComponent("folder/deep/b.txt")), "b")
        }
    }

    func testMovesSymlinksThemselves() throws {
        try forBothPaths { mover in
            let real = try write("real", to: root.appendingPathComponent("real/file.txt")).deletingLastPathComponent()
            for (name, target) in [("broken", "/nonexistent"), ("folderLink", real.path)] {
                let link = src.appendingPathComponent(name)
                try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target)
                _ = try mover.move(from: link, to: dest.appendingPathComponent(name))
                XCTAssertFalse(exists(link))
                XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: dest.appendingPathComponent(name).path), target)
            }
            XCTAssertEqual(read(real.appendingPathComponent("file.txt")), "real")
        }
    }

    func testReplacePutsOldItemInTrash() throws {
        try forBothPaths { mover in
            let source = try write("new", to: src.appendingPathComponent("onehop-test.txt"))
            let target = try write("old", to: dest.appendingPathComponent("onehop-test.txt"))
            assertThrows(.targetExists) { _ = try mover.move(from: source, to: target) }

            let outcome = try mover.move(from: source, to: target, replacing: true)
            let old = try XCTUnwrap(outcome.trashedItem)
            trashed.append(old)
            XCTAssertTrue(exists(old))
            XCTAssertTrue(old.lastPathComponent.hasPrefix("onehop-test"))
            XCTAssertEqual(read(target), "new")
            XCTAssertEqual(try names(in: dest), ["onehop-test.txt"])
        }
    }

    func testRefusesToReplaceFolderThatContainsSource() throws {
        try forBothPaths { mover in
            let file = try write("precious", to: dest.appendingPathComponent("foo/foo/x"))
            assertThrows(.replacementContainsSource) {
                _ = try mover.move(from: file.deletingLastPathComponent(), to: dest.appendingPathComponent("foo"), replacing: true)
            }
            XCTAssertEqual(read(file), "precious")
        }
    }

    func testRefusesToMoveFolderIntoItself() throws {
        try forBothPaths { mover in
            let inner = src.appendingPathComponent("outer/inner")
            try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
            assertThrows(.destinationInsideSource) {
                _ = try mover.move(from: src.appendingPathComponent("outer"), to: inner.appendingPathComponent("outer"))
            }
            XCTAssertTrue(exists(inner))
        }
    }

    func testCancelledCopyLeavesEverythingAsItWas() throws {
        let source = src.appendingPathComponent("folder")
        for index in 0..<5 { try write("new", to: source.appendingPathComponent("\(index).txt")) }
        let old = try write("old", to: dest.appendingPathComponent("folder/old.txt"))
        var checks = 0
        assertThrows(.cancelled) {
            _ = try FileMover(alwaysCopy: true).move(from: source, to: dest.appendingPathComponent("folder"), replacing: true, isCancelled: {
                checks += 1
                return checks > 8
            })
        }
        XCTAssertEqual(try names(in: source).count, 5)
        XCTAssertEqual(read(old), "old")
        XCTAssertEqual(try names(in: dest), ["folder"])
    }

    func testCopyKeepsMetadataAndReportsProgress() throws {
        let source = src.appendingPathComponent("data.bin")
        try Data(count: 5_000_000).write(to: source)
        let date = Date(timeIntervalSince1970: 1_500_000_000)
        try FileManager.default.setAttributes([.modificationDate: date, .posixPermissions: 0o640], ofItemAtPath: source.path)
        try run("/usr/bin/xattr", ["-w", "user.demo", "value", source.path])
        try run("/bin/chmod", ["+a", "everyone deny append", source.path])

        var progress: [Int64] = []
        let target = dest.appendingPathComponent("data.bin")
        _ = try FileMover(alwaysCopy: true).move(from: source, to: target, progress: { progress.append($0) })

        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, date)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640)
        XCTAssertEqual(getxattr(target.path, "user.demo", nil, 0, 0, 0), 5)
        let acl = acl_get_file(target.path, ACL_TYPE_EXTENDED)
        XCTAssertNotNil(acl)
        if let acl { acl_free(UnsafeMutableRawPointer(acl)) }
        XCTAssertEqual(progress.last, 5_000_000)
        XCTAssertEqual(progress, progress.sorted())
    }

    func testLockedItemIsReported() throws {
        try forBothPaths { mover in
            let source = try write("a", to: src.appendingPathComponent("locked"))
            try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: source.path)
            assertThrows(.sourceLocked) { _ = try mover.move(from: source, to: dest.appendingPathComponent("locked")) }
            try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: source.path)
        }
    }

    func testAvailableNames() throws {
        try write("", to: dest.appendingPathComponent("a.txt"))
        try write("", to: dest.appendingPathComponent("a 2.txt"))
        try write("", to: dest.appendingPathComponent("v1.2/x"))
        XCTAssertEqual(FileMover.availableURL(for: dest.appendingPathComponent("a.txt")).lastPathComponent, "a 3.txt")
        XCTAssertEqual(FileMover.availableURL(for: dest.appendingPathComponent("v1.2")).lastPathComponent, "v1.2 2")
    }

    // MARK: - Real second volumes

    func testOtherVolumes() throws {
        for fileSystem in ["ExFAT", "HFS+", "APFS"] {
            try withDiskImage(fileSystem: fileSystem, megabytes: 40) { volume in
                XCTAssertGreaterThan(try XCTUnwrap(FileMover.availableCapacity(at: volume)), 10_000_000, fileSystem)
                assertThrows(.sourceIsVolume) { _ = try FileMover().move(from: volume, to: dest.appendingPathComponent("volume")) }

                let file = try write("hello", to: src.appendingPathComponent("folder/a.txt"))
                try run("/usr/bin/xattr", ["-w", "user.demo", "value", file.path])
                try run("/bin/chmod", ["+a", "everyone deny append", file.path])
                let folder = file.deletingLastPathComponent()
                XCTAssertTrue(FileMover().requiresCopy(from: folder, to: volume))
                _ = try FileMover().move(from: folder, to: volume.appendingPathComponent("folder"))
                XCTAssertFalse(exists(folder), fileSystem)
                XCTAssertEqual(read(volume.appendingPathComponent("folder/a.txt")), "hello", fileSystem)
                XCTAssertFalse(try names(in: volume).contains { $0.hasPrefix(".onehop") }, fileSystem)
            }
            try FileManager.default.removeItem(at: root.appendingPathComponent("image.dmg"))
        }
    }

    func testFullDiskKeepsOldAndNewItem() throws {
        try withDiskImage(fileSystem: "HFS+", megabytes: 20) { volume in
            let source = src.appendingPathComponent("big.bin")
            try Data(count: 40_000_000).write(to: source)
            let target = try write("old", to: volume.appendingPathComponent("big.bin"))
            XCTAssertThrowsError(try FileMover().move(from: source, to: target, replacing: true)) {
                XCTAssertEqual(($0 as NSError).code, Int(ENOSPC))
            }
            XCTAssertEqual(read(target), "old")
            XCTAssertEqual(FileMover.size(of: source), 40_000_000)
            XCTAssertFalse(try names(in: volume).contains { $0.hasPrefix(".onehop") })
        }
    }
}
