import SwiftUI
import AppKit
import Combine

struct ProgressViewUI: View {
    @ObservedObject var manager: OperationsManager
    
    var body: some View {
        VStack(spacing: 0) {
            Text("Operations")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color.gray.opacity(0.1))
            
            if manager.tasks.isEmpty {
                VStack {
                    Spacer()
                    Text("No active operations")
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(manager.tasks) { task in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(task.statusTitle)
                            .font(.system(size: 13, weight: .medium))
                        
                        ProgressView(value: task.progress)
                            .progressViewStyle(.linear)
                        
                        HStack {
                            Text(task.currentItemName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if task.totalBytes > 0 {
                                Text(task.formattedByteProgress)
                            } else {
                                Text("\(task.completedFiles)/\(task.totalFiles)")
                            }
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 5)
                    .listRowInsets(EdgeInsets())
                }
                .listStyle(PlainListStyle())
            }
        }
        .frame(minWidth: 350, minHeight: 150)
        .frame(maxWidth: 500, maxHeight: 600)
    }
}

class ProgressWindowController: NSObject {
    var window: NSWindow?
    let manager = OperationsManager()
    private var cancellables = Set<AnyCancellable>()
    
    override init() {
        super.init()
        
        // Observe tasks to automatically close window when complete
        manager.$tasks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tasks in
                if tasks.isEmpty && self?.window?.isVisible == true {
                    // Slight delay to allow the last completion state to be seen
                    // Note: OperationsManager.completeTask already has a 1s delay
                    self?.window?.close()
                }
            }
            .store(in: &cancellables)
    }
    
    func show() {
        if window == nil {
            let view = ProgressViewUI(manager: manager)
            let hostingController = NSHostingController(rootView: view)
            
            window = NSWindow(contentViewController: hostingController)
            window?.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window?.title = "OneHop Operations"
            window?.setContentSize(NSSize(width: 350, height: 250))
            window?.center()
            window?.isReleasedWhenClosed = false
            window?.level = .floating
        }
        
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
