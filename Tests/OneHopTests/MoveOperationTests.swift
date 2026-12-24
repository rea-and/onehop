import XCTest
@testable import OneHop

final class MoveOperationTests: FileTestCase {
    private func perform(
        _ items: [PlannedMove],
        isUndo: Bool = false,
        mover: FileMover = FileMover(),
        capacity: @escaping (URL) -> Int64? = { _ in nil },
        onCollision: @escaping (String) -> CollisionResponse = { XCTFail("Unexpected collision: \($0)"); return CollisionResponse(decision: .cancel) }
    ) -> MoveOperation {
        let operation = MoveOperation(items: items, title: "Test", isUndo: isUndo, manager: OperationsManager(), mover: mover, availableCapacity: capacity, collisionHandler: onCollision)
        OperationQueue().addOperations([operation], waitUntilFinished: true)
        trashed += operation.result.undo.compactMap(\.restore)
        return operation
    }

    private func plan(_ names: String...) -> [PlannedMove] {
        MoveOperation.plan(paths: names.map { src.appendingPathComponent($0).path }, destination: dest)
    }

    func testItemAlreadyInDestinationIsSkippedWithoutAsking() throws {
        let file = try write("precious", to: dest.appendingPathComponent("a.txt"))
        let link = root.appendingPathComponent("destLink")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dest)

        for path in [file.path, link.appendingPathComponent("a.txt").path] {
            let result = perform(MoveOperation.plan(paths: [path], destination: dest)).result
            XCTAssertEqual(result.skippedCount, 1)
            XCTAssertEqual(result.errors, [])
            XCTAssertEqual(read(file), "precious")
        }
    }

    func testKeepBothAppliesToAll() throws {
        for name in ["a.txt", "b.txt"] {
            try write("new", to: src.appendingPathComponent(name))
            try write("old", to: dest.appendingPathComponent(name))
        }
        var questions = 0
        let result = perform(plan("a.txt", "b.txt"), onCollision: { _ in
            questions += 1
            return CollisionResponse(decision: .keepBoth, applyToAll: true)
        }).result
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(result.movedCount, 2)
        XCTAssertEqual(try names(in: dest), ["a 2.txt", "a.txt", "b 2.txt", "b.txt"])
        XCTAssertEqual(read(dest.appendingPathComponent("a.txt")), "old")
    }

    func testCancelStopsRemainingItems() throws {
        for name in ["a", "b", "c"] { try write("new", to: src.appendingPathComponent(name)) }
        try write("old", to: dest.appendingPathComponent("b"))
        let operation = perform(plan("a", "b", "c"), onCollision: { _ in CollisionResponse(decision: .cancel) })
        XCTAssertTrue(operation.result.wasCancelled)
        XCTAssertEqual(operation.result.movedCount, 1)
        XCTAssertEqual(operation.remaining.map(\.source.lastPathComponent), ["b", "c"])
        XCTAssertEqual(try names(in: src), ["b", "c"])
    }

    func testUndo() throws {
        try write("a", to: src.appendingPathComponent("a.txt"))
        try write("b", to: src.appendingPathComponent("folder/b.txt"))
        let first = perform(plan("a.txt", "folder"))
        XCTAssertEqual(try names(in: src), [])

        let undo = perform(first.result.undo, isUndo: true)
        XCTAssertEqual(undo.result.errors, [])
        XCTAssertTrue(undo.remaining.isEmpty)
        XCTAssertEqual(try names(in: src), ["a.txt", "folder"])
        XCTAssertEqual(try names(in: dest), [])
    }

    func testUndoAfterReplacePutsOldItemBackOrSaysSo() throws {
        let source = try write("new", to: src.appendingPathComponent("onehop-test.txt"))
        let target = try write("old", to: dest.appendingPathComponent("onehop-test.txt"))
        let first = perform(plan("onehop-test.txt"), onCollision: { _ in CollisionResponse(decision: .replace) })
        XCTAssertEqual(read(target), "new")

        let undo = perform(first.result.undo, isUndo: true)
        XCTAssertEqual(read(source), "new")
        // macOS can deny taking items out of the Trash, depending on the app's permissions.
        if undo.result.errors.isEmpty {
            XCTAssertEqual(read(target), "old")
        } else {
            XCTAssertTrue(undo.result.errors[0].contains("still in the Trash"))
        }
    }

    func testNotEnoughSpaceOnlyMattersForCopies() throws {
        try write("12345", to: src.appendingPathComponent("a"))
        let copy = perform(plan("a"), mover: FileMover(alwaysCopy: true), capacity: { _ in 3 })
        XCTAssertEqual(copy.result.errors.count, 1)
        XCTAssertEqual(copy.remaining.count, 1)
        XCTAssertEqual(perform(plan("a"), capacity: { _ in 3 }).result.movedCount, 1)
    }

    func testFinderURLs() {
        XCTAssertEqual(FinderIntegrator.path(fromFinderURL: "file:///tmp/n%20"), "/tmp/n ")
        XCTAssertEqual(FinderIntegrator.path(fromFinderURL: "file:///tmp/%C3%A9%7C%7C%7C/"), "/tmp/é|||")
        XCTAssertNil(FinderIntegrator.path(fromFinderURL: ""))
        XCTAssertNil(FinderIntegrator.path(fromFinderURL: nil))
    }

    func testDestinationStoreKeepsFolderFromVersion1() throws {
        let suite = "OneHopTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("/old", forKey: "destinationFolder")

        let store = DestinationStore(defaults: defaults)
        XCTAssertEqual(store.defaultFolder, "/old")
        store.add("/new")
        store.makeDefault("/new")
        store.remove("/new")
        XCTAssertEqual(DestinationStore(defaults: defaults).folders, ["/old"])
        XCTAssertEqual(DestinationStore(defaults: defaults).defaultFolder, "/old")
    }
}
