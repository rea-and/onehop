import SwiftUI
import AppKit

@main
struct OneHopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    var progressController = ProgressWindowController()
    @AppStorage("destinationFolder") private var destinationFolder: String = ""
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        print("Application did finish launching")
        // Create status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            // Try to set image, fallback to text if fails (debugging visibility)
            if let image = NSImage(systemSymbolName: "m.circle.fill", accessibilityDescription: "OneHop") {
                button.image = image
            } else {
                button.title = "M"
            }
            button.action = #selector(handleButtonClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }
    
    @objc func handleButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        
        if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            // Right click / Control Click -> Show Menu
            showMenu(sender)
        } else if event.type == .leftMouseUp {
            // Left click -> Move Files
            moveFiles()
        }
    }
    
    func showMenu(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(terminateApp), keyEquivalent: "q"))
        
        statusItem.menu = menu
        sender.performClick(nil) // Trigger the menu
        statusItem.menu = nil // specific trick: set menu, click, remove menu to handling right click popup correctly
    }
    
    @objc func terminateApp() {
        NSApp.terminate(nil)
    }
    
    enum CollisionDecision {
        case overwrite
        case skip
        case cancel
    }
    
    private let moveQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        queue.name = "com.onehop.moveQueue"
        return queue
    }()
    
    func moveFiles() {
        let destination = destinationFolder
        
        if destination.isEmpty {
            openSettings()
            return
        }
        
        // CRITICAL: Capture selection ON THE MAIN THREAD immediately
        let selectionResult = FinderIntegrator.getSelectedFilePaths()
        
        switch selectionResult {
        case .failure(let error):
            self.handleMoveError(error)
        case .success(let paths):
            let operation = MoveOperation(
                paths: paths,
                destination: destination,
                manager: progressController.manager,
                showProgress: { [weak self] in
                    self?.progressController.show()
                },
                collisionHandler: { [weak self] fileName in
                    return self?.showCollisionAlert(fileName: fileName) ?? .skip
                }
            )
            moveQueue.addOperation(operation)
        }
    }
    
    // MoveOperation class to encapsulate a single move task
    class MoveOperation: Operation {
        let paths: [String]
        let destination: String
        let manager: OperationsManager
        let showProgress: () -> Void
        let collisionHandler: (String) -> CollisionDecision
        
        private var taskId: UUID?
        
        init(paths: [String], destination: String, manager: OperationsManager, showProgress: @escaping () -> Void, collisionHandler: @escaping (String) -> CollisionDecision) {
            self.paths = paths
            self.destination = destination
            self.manager = manager
            self.showProgress = showProgress
            self.collisionHandler = collisionHandler
            super.init()
        }
        
        override func main() {
            if isCancelled { return }
            
            let totalBytes = calculateTotalSize(paths: paths)
            let tid = manager.startTask(destination: destination, files: paths, totalBytes: totalBytes)
            self.taskId = tid
            
            DispatchQueue.main.async {
                self.showProgress()
            }
            
            let fileManager = FileManager.default
            let destURL = URL(fileURLWithPath: destination)
            var completedFiles = 0
            var completedBytes: Int64 = 0
            
            moveLoop: for path in paths {
                if isCancelled { break }
                
                let srcURL = URL(fileURLWithPath: path)
                let fileName = srcURL.lastPathComponent
                let targetURL = destURL.appendingPathComponent(fileName)
                let fileSize = (try? fileManager.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
                
                manager.updateTask(id: tid, currentItem: "Moving \(fileName)...", completed: completedFiles, completedBytes: completedBytes)
                
                guard fileManager.fileExists(atPath: srcURL.path) else {
                    completedFiles += 1
                    completedBytes += fileSize
                    continue
                }
                
                if fileManager.fileExists(atPath: targetURL.path) {
                    let decision = collisionHandler(fileName)
                    
                    switch decision {
                    case .skip:
                        completedFiles += 1
                        completedBytes += fileSize
                        continue moveLoop
                    case .cancel:
                        break moveLoop
                    case .overwrite:
                        do {
                            try fileManager.removeItem(at: targetURL)
                        } catch {
                            completedFiles += 1
                            completedBytes += fileSize
                            continue moveLoop
                        }
                    }
                }
                
                do {
                    if isOnSameVolume(url1: srcURL, url2: destURL) {
                        try fileManager.moveItem(at: srcURL, to: targetURL)
                        completedBytes += fileSize
                    } else {
                        try moveWithProgress(from: srcURL, to: targetURL, tid: tid, currentCompletedBytes: completedBytes)
                        completedBytes += fileSize
                    }
                } catch {
                    print("Failed to move \(fileName): \(error)")
                    completedBytes += fileSize
                }
                
                completedFiles += 1
                manager.updateTask(id: tid, currentItem: "Done \(fileName)", completed: completedFiles, completedBytes: completedBytes)
            }
            
            manager.completeTask(id: tid)
        }
        
        private func calculateTotalSize(paths: [String]) -> Int64 {
            let fileManager = FileManager.default
            var total: Int64 = 0
            for path in paths {
                if let attrs = try? fileManager.attributesOfItem(atPath: path) {
                    total += attrs[.size] as? Int64 ?? 0
                }
            }
            return total
        }
        
        private func isOnSameVolume(url1: URL, url2: URL) -> Bool {
            let values1 = try? url1.resourceValues(forKeys: [.volumeIdentifierKey])
            let values2 = try? url2.resourceValues(forKeys: [.volumeIdentifierKey])
            return values1?.volumeIdentifier?.isEqual(values2?.volumeIdentifier) ?? false
        }
        
        private func moveWithProgress(from src: URL, to dst: URL, tid: UUID, currentCompletedBytes: Int64) throws {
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
                if isCancelled { break }
                let bytesRead = inputStream.read(buffer, maxLength: bufferSize)
                if bytesRead < 0 { throw inputStream.streamError ?? NSError(domain: "OneHop", code: 3, userInfo: nil) }
                if bytesRead == 0 { break }
                
                var offset = 0
                while offset < bytesRead {
                    if isCancelled { break }
                    let written = outputStream.write(buffer.advanced(by: offset), maxLength: bytesRead - offset)
                    if written < 0 { throw outputStream.streamError ?? NSError(domain: "OneHop", code: 4, userInfo: nil) }
                    offset += written
                    bytesWrittenTotal += Int64(written)
                    manager.updateTaskProgress(id: tid, completedBytes: currentCompletedBytes + bytesWrittenTotal)
                }
            }
            
            if !isCancelled {
                let attrs = try fileManager.attributesOfItem(atPath: src.path)
                try fileManager.setAttributes(attrs, ofItemAtPath: dst.path)
                try fileManager.removeItem(at: src)
            }
        }
    }
    
    private func showCollisionAlert(fileName: String) -> CollisionDecision {
        let semaphore = DispatchSemaphore(value: 0)
        var decision: CollisionDecision = .skip
        
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "File already exists"
            alert.informativeText = "A file named \"\(fileName)\" already exists in the destination folder. What would you like to do?"
            alert.addButton(withTitle: "Overwrite") // First button (default)
            alert.addButton(withTitle: "Skip")      // Second button
            alert.addButton(withTitle: "Cancel")    // Third button
            
            let response = alert.runModal()
            
            if response == .alertFirstButtonReturn {
                decision = .overwrite
            } else if response == .alertSecondButtonReturn {
                decision = .skip
            } else {
                decision = .cancel
            }
            
            semaphore.signal()
        }
        
        semaphore.wait()
        return decision
    }
    
    func handleMoveError(_ error: FinderError) {
        let alert = NSAlert()
        switch error {
        case .noSelection:
            alert.messageText = "No items selected"
            alert.informativeText = "Please select files or folders in Finder to move."
        case .scriptError(let message):
            alert.messageText = "Move Failed"
            alert.informativeText = message
        }
        alert.runModal()
    }
    
    @objc func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView()
            let hostingController = NSHostingController(rootView: view)
            
            settingsWindow = NSWindow(contentViewController: hostingController)
            settingsWindow?.title = "Mover Settings"
            settingsWindow?.setContentSize(NSSize(width: 400, height: 200))
            settingsWindow?.styleMask = [.titled, .closable, .miniaturizable]
            settingsWindow?.center()
            settingsWindow?.isReleasedWhenClosed = false
        }
        
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
