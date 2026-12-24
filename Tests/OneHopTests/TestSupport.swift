import XCTest
@testable import OneHop

/// A temporary folder with `src` and `dest` inside. Replaced items that reach the Trash are removed again.
class FileTestCase: XCTestCase {
    var root: URL!
    var src: URL!
    var dest: URL!
    var trashed: [URL] = []

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("OneHopTests-\(UUID().uuidString)")
        src = root.appendingPathComponent("src")
        dest = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        for item in trashed { try? FileManager.default.removeItem(at: item) }
        try FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func write(_ text: String, to url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func read(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    func exists(_ url: URL) -> Bool {
        FileMover.itemExists(at: url)
    }

    func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    @discardableResult
    func run(_ command: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// Mounts a small disk image, runs the body with its folder, and removes it again.
    func withDiskImage(fileSystem: String, megabytes: Int, _ body: (URL) throws -> Void) throws {
        let image = root.appendingPathComponent("image.dmg")
        let mount = root.appendingPathComponent("volume")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        guard try run("/usr/bin/hdiutil", ["create", "-size", "\(megabytes)m", "-fs", fileSystem, "-volname", "OneHopTest", image.path]) == 0,
              try run("/usr/bin/hdiutil", ["attach", image.path, "-nobrowse", "-mountpoint", mount.path]) == 0 else {
            throw XCTSkip("Disk images aren't available here")
        }
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        try body(mount)
    }
}
