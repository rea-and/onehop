import Foundation

class OperationsManager {
    var completedBytes: Int64 = 0
    func updateTaskProgress(id: UUID, completedBytes: Int64) {
        self.completedBytes = completedBytes
        print("Progress update: \(completedBytes) bytes")
    }
}

let manager = OperationsManager()
let taskId = UUID()

func moveWithProgress(from src: URL, to dst: URL, taskId: UUID, currentCompletedBytes: Int64) throws {
    let fileManager = FileManager.default
    let bufferSize = 1024 * 1024 // 1MB chunks
    
    guard let inputStream = InputStream(url: src) else {
        throw NSError(domain: "OneHop", code: 1, userInfo: nil)
    }
    guard let outputStream = OutputStream(url: dst, append: false) else {
        throw NSError(domain: "OneHop", code: 2, userInfo: nil)
    }
    
    inputStream.open()
    outputStream.open()
    defer {
        inputStream.close()
        outputStream.close()
    }
    
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    
    var bytesWrittenTotal: Int64 = 0
    while inputStream.hasBytesAvailable {
        let bytesRead = inputStream.read(buffer, maxLength: bufferSize)
        if bytesRead < 0 { throw inputStream.streamError ?? NSError(domain: "OneHop", code: 3, userInfo: nil) }
        if bytesRead == 0 { break }
        
        var offset = 0
        while offset < bytesRead {
            let written = outputStream.write(buffer.advanced(by: offset), maxLength: bytesRead - offset)
            if written < 0 { throw outputStream.streamError ?? NSError(domain: "OneHop", code: 4, userInfo: nil) }
            offset += written
            bytesWrittenTotal += Int64(written)
            manager.updateTaskProgress(id: taskId, completedBytes: currentCompletedBytes + bytesWrittenTotal)
        }
    }
}

let src = "test_src"
let dst = "test_dst"
let data = Data(repeating: 0, count: 5 * 1024 * 1024) // 5MB
try? data.write(to: URL(fileURLWithPath: src))

print("Starting move simulation...")
do {
    try moveWithProgress(from: URL(fileURLWithPath: src), to: URL(fileURLWithPath: dst), taskId: taskId, currentCompletedBytes: 0)
    print("Move simulation finished successfully.")
    if manager.completedBytes == 5 * 1024 * 1024 {
        print("SUCCESS: Target byte count reached.")
    } else {
        print("FAILURE: Target byte count mismatch.")
    }
} catch {
    print("Error: \(error)")
}

try? FileManager.default.removeItem(atPath: src)
try? FileManager.default.removeItem(atPath: dst)
