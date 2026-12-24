import SwiftUI
import AppKit
import Combine

struct ProgressViewUI: View {
    @ObservedObject var manager: OperationsManager

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(manager.tasks) { task in
                    TaskRow(
                        task: task,
                        onCancel: { manager.cancelTask(id: task.id) },
                        onDismiss: { manager.dismissTask(id: task.id) }
                    )
                    Divider()
                }
            }
        }
        .frame(minWidth: 350, maxWidth: .infinity, minHeight: 110, maxHeight: .infinity)
    }
}

struct TaskRow: View {
    let task: MoveTask
    let onCancel: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if task.isFinished {
                    Image(systemName: task.errors.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(task.errors.isEmpty ? .green : .orange)
                        .accessibilityHidden(true)
                }
                Text(task.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(action: task.isFinished ? onDismiss : onCancel) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .disabled(task.isCancelling && !task.isFinished)
                .help(task.isFinished ? "Dismiss" : "Cancel")
                .accessibilityLabel(task.isFinished ? "Dismiss" : "Cancel move")
            }

            if let summary = task.summary {
                Text(summary)
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(Array(task.errors.enumerated()), id: \.offset) { _, error in
                    Text(error)
                        .font(.caption)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ProgressView(value: task.progress)
                    .progressViewStyle(.linear)
                HStack {
                    Text(task.isCancelling ? "Cancelling…" : task.currentItemName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(task.progressText)
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .padding(12)
    }
}

/// Shows the progress window while there is something in it, without taking focus from Finder.
final class ProgressWindowController: NSObject, NSWindowDelegate {
    let manager = OperationsManager()

    private var window: NSPanel?
    private var knownTasks = Set<UUID>()
    private var tasksWithErrors = Set<UUID>()
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        manager.$tasks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tasks in self?.tasksChanged(tasks) }
            .store(in: &cancellables)
    }

    private func tasksChanged(_ tasks: [MoveTask]) {
        let ids = Set(tasks.map(\.id))
        let failed = Set(tasks.filter { !$0.errors.isEmpty }.map(\.id))
        // Reopen a window that the user closed only for new moves and new errors.
        let needsAttention = !ids.isSubset(of: knownTasks) || !failed.isSubset(of: tasksWithErrors)
        knownTasks = ids
        tasksWithErrors = failed

        if tasks.isEmpty {
            window?.orderOut(nil)
        } else if needsAttention {
            show()
        }
    }

    private func show() {
        if window == nil {
            let panel = NSPanel(contentViewController: NSHostingController(rootView: ProgressViewUI(manager: manager)))
            panel.styleMask = [.titled, .closable, .resizable, .nonactivatingPanel]
            panel.title = "OneHop"
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = true
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.setContentSize(NSSize(width: 380, height: 150))
            panel.center()
            window = panel
        }
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        manager.dismissFinishedTasks()
    }
}
