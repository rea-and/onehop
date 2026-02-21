import Foundation
import Combine

struct MoveTask: Identifiable {
    let id = UUID()
    let destination: String
    var totalFiles: Int
    var completedFiles: Int = 0
    var currentItemName: String = ""
    var errors: [String] = []
    
    var progress: Double {
        guard totalFiles > 0 else { return 0 }
        return Double(completedFiles) / Double(totalFiles)
    }
    
    var statusTitle: String {
        return "Moving to \(URL(fileURLWithPath: destination).lastPathComponent)"
    }
}

class OperationsManager: ObservableObject {
    @Published var tasks: [MoveTask] = []
    
    func startTask(destination: String, files: [String]) -> UUID {
        let task = MoveTask(destination: destination, totalFiles: files.count)
        DispatchQueue.main.async {
            self.tasks.append(task)
        }
        return task.id
    }
    
    func updateTask(id: UUID, currentItem: String, completed: Int) {
        DispatchQueue.main.async {
            guard let index = self.tasks.firstIndex(where: { $0.id == id }) else { return }
            var task = self.tasks[index]
            task.currentItemName = currentItem
            task.completedFiles = completed
            self.tasks[index] = task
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
