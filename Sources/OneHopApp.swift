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
    
    func moveFiles() {
        let destination = destinationFolder
        
        if destination.isEmpty {
            openSettings()
            return
        }
        
        // 1. Get paths synchronously (fast enough usually, or could be async but Finder needs main thread access sometimes? 
        // AppleScript execution is safe on background usually, but let's keep it clean)
        // Actually, Finder selection retrieval should happen quickly.
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            let selectionResult = FinderIntegrator.getSelectedFilePaths()
            
            switch selectionResult {
            case .failure(let error):
                DispatchQueue.main.async {
                    self.handleMoveError(error)
                }
            case .success(let paths):
                // 2. Start Task
                let taskId = self.progressController.manager.startTask(destination: destination, files: paths)
                
                DispatchQueue.main.async {
                    self.progressController.show()
                }
                
                // 3. Perform Moves
                let fileManager = FileManager.default
                let destURL = URL(fileURLWithPath: destination)
                var completed = 0
                
                for path in paths {
                    let srcURL = URL(fileURLWithPath: path)
                    let fileName = srcURL.lastPathComponent
                    let targetURL = destURL.appendingPathComponent(fileName)
                    
                    self.progressController.manager.updateTask(id: taskId, currentItem: "Moving \(fileName)...", completed: completed)
                    
                    do {
                        // Check if exists
                        if fileManager.fileExists(atPath: targetURL.path) {
                            print("Target exists: \(fileName)")
                            // Skip or Error? For now skip/log.
                        } else {
                            try fileManager.moveItem(at: srcURL, to: targetURL)
                            print("Moved: \(fileName)")
                        }
                    } catch {
                        print("Failed to move \(fileName): \(error)")
                    }
                    
                    completed += 1
                    self.progressController.manager.updateTask(id: taskId, currentItem: "Done \(fileName)", completed: completed)
                }
                
                self.progressController.manager.completeTask(id: taskId)
            }
        }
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
