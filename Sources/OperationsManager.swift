import Foundation
import Combine

struct MoveTask: Identifiable {
    let id = UUID()
    let destination: String
    var totalFiles: Int
    var completedFiles: Int = 0
    var totalBytes: Int64 = 0
    var completedBytes: Int64 = 0
    var currentItemName: String = ""
    var errors: [String] = []
    
    var progress: Double {
        if totalBytes > 0 {
            return Double(completedBytes) / Double(totalBytes)
        }
        guard totalFiles > 0 else { return 0 }
        return Double(completedFiles) / Double(totalFiles)
    }
    
    var formattedByteProgress: String {
        guard totalBytes > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useAll]
        formatter.countStyle = .file
        return "\(formatter.string(fromByteCount: completedBytes)) of \(formatter.string(fromByteCount: totalBytes))"
    }
    
    var statusTitle: String {
        return "Moving to \(URL(fileURLWithPath: destination).lastPathComponent)"
    }
}

class OperationsManager: ObservableObject {
    @Published var tasks: [MoveTask] = []
    
    func startTask(destination: String, files: [String], totalBytes: Int64 = 0) -> UUID {
        let task = MoveTask(destination: destination, totalFiles: files.count, totalBytes: totalBytes)
        DispatchQueue.main.async {
            self.tasks.append(task)
        }
        return task.id
    }
    
    func updateTask(id: UUID, currentItem: String, completed: Int, completedBytes: Int64? = nil) {
        DispatchQueue.main.async {
            guard let index = self.tasks.firstIndex(where: { $0.id == id }) else { return }
            var task = self.tasks[index]
            task.currentItemName = currentItem
            task.completedFiles = completed
            if let bytes = completedBytes {
                task.completedBytes = bytes
            }
            self.tasks[index] = task
        }
    }
    
    func updateTaskProgress(id: UUID, completedBytes: Int64) {
        DispatchQueue.main.async {
            guard let index = self.tasks.firstIndex(where: { $0.id == id }) else { return }
            self.tasks[index].completedBytes = completedBytes
        }
    }
    
    func completeTask(id: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.tasks.removeAll(where: { $0.id == id })
        }
    }
    
    func failTask(id: UUID, error: String) {
        // Handle error state or just remove for now? 
        // Ideally show error. For now, keep it simple, maybe log it.
        print("Task \(id) failed: \(error)")
        completeTask(id: id)
    }
}
