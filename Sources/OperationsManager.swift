import Foundation
import Combine

struct MoveTask: Identifiable {
    let id = UUID()
    let title: String
    let totalFiles: Int
    var completedFiles = 0
    var totalBytes: Int64 = 0
    var completedBytes: Int64 = 0
    var currentItemName = ""
    var isCancelling = false
    /// Set once the task has finished.
    var summary: String?
    var errors: [String] = []

    var isFinished: Bool { summary != nil }

    var progress: Double {
        if isFinished { return 1 }
        if totalBytes > 0 { return min(1, Double(completedBytes) / Double(totalBytes)) }
        guard totalFiles > 0 else { return 0 }
        return Double(completedFiles) / Double(totalFiles)
    }

    var progressText: String {
        guard totalBytes > 0 else { return "\(completedFiles) of \(totalFiles)" }
        let format = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        return "\(format(min(completedBytes, totalBytes))) of \(format(totalBytes))"
    }
}

/// The list of moves shown in the progress window. Every method can be called from any thread.
final class OperationsManager: ObservableObject {
    /// Only changed on the main thread.
    @Published private(set) var tasks: [MoveTask] = []

    private struct PendingUpdate {
        var currentItem: String?
        var completedFiles: Int?
        var completedBytes: Int64?
    }

    private let lock = NSLock()
    private var pendingUpdates: [UUID: PendingUpdate] = [:]
    private var isFlushScheduled = false
    private var cancelHandlers: [UUID: () -> Void] = [:]

    private let updateInterval: TimeInterval = 0.1
    private let finishedDisplayTime: TimeInterval

    init(finishedDisplayTime: TimeInterval = 2.5) {
        self.finishedDisplayTime = finishedDisplayTime
    }

    func startTask(title: String, totalFiles: Int, onCancel: @escaping () -> Void) -> UUID {
        let task = MoveTask(title: title, totalFiles: totalFiles)
        lock.withLock { cancelHandlers[task.id] = onCancel }
        DispatchQueue.main.async { self.tasks.append(task) }
        return task.id
    }

    func setTotalBytes(id: UUID, _ totalBytes: Int64) {
        DispatchQueue.main.async { self.modify(id) { $0.totalBytes = totalBytes } }
    }

    func updateTask(id: UUID, currentItem: String, completed: Int, completedBytes: Int64) {
        enqueue(id) {
            $0.currentItem = currentItem
            $0.completedFiles = completed
            $0.completedBytes = completedBytes
        }
    }

    func updateTaskProgress(id: UUID, completedBytes: Int64) {
        enqueue(id) { $0.completedBytes = completedBytes }
    }

    /// Successful tasks disappear by themselves. Tasks with errors stay until dismissed.
    func finishTask(id: UUID, summary: String, errors: [String]) {
        lock.withLock {
            pendingUpdates[id] = nil
            cancelHandlers[id] = nil
        }
        DispatchQueue.main.async {
            self.modify(id) {
                $0.summary = summary
                $0.errors = errors
            }
            guard errors.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + self.finishedDisplayTime) { self.dismissTask(id: id) }
        }
    }

    func cancelTask(id: UUID) {
        let handler = lock.withLock { cancelHandlers[id] }
        handler?()
        DispatchQueue.main.async { self.modify(id) { $0.isCancelling = true } }
    }

    func dismissTask(id: UUID) {
        DispatchQueue.main.async { self.tasks.removeAll { $0.id == id } }
    }

    func dismissFinishedTasks() {
        DispatchQueue.main.async { self.tasks.removeAll { $0.isFinished } }
    }

    // MARK: - Throttled updates

    private func enqueue(_ id: UUID, _ change: (inout PendingUpdate) -> Void) {
        let shouldSchedule: Bool = lock.withLock {
            change(&pendingUpdates[id, default: PendingUpdate()])
            defer { isFlushScheduled = true }
            return !isFlushScheduled
        }
        guard shouldSchedule else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + updateInterval) { [weak self] in self?.flush() }
    }

    private func flush() {
        let updates = lock.withLock {
            defer {
                pendingUpdates.removeAll()
                isFlushScheduled = false
            }
            return pendingUpdates
        }
        for (id, update) in updates {
            modify(id) {
                if let currentItem = update.currentItem { $0.currentItemName = currentItem }
                if let completedFiles = update.completedFiles { $0.completedFiles = completedFiles }
                if let completedBytes = update.completedBytes { $0.completedBytes = completedBytes }
            }
        }
    }

    private func modify(_ id: UUID, _ change: (inout MoveTask) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        change(&tasks[index])
    }
}
