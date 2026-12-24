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

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private let progressController = ProgressWindowController()
    private let store = DestinationStore()
    private lazy var hotKey = HotKey { [weak self] in self?.moveToDefault() }

    private var activeOperations: [MoveOperation] = []
    private var lastMove: [PlannedMove] = []
    private var quitWhenIdle = false

    private let moveQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        queue.name = "com.onehop.moveQueue"
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "m.circle.fill", accessibilityDescription: "OneHop")
            button.toolTip = "Click to move the Finder selection. Right-click for more."
            button.action = #selector(handleButtonClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        if UserDefaults.standard.bool(forKey: HotKey.enabledKey) {
            hotKey.setEnabled(true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if activeOperations.isEmpty { return .terminateNow }
        if !quitWhenIdle && Alerts.confirmQuit(activeMoves: activeOperations.count) {
            // The moves may have finished while the alert was open.
            if activeOperations.isEmpty { return .terminateNow }
            quitWhenIdle = true
            activeOperations.forEach { $0.cancel() }
        }
        return .terminateCancel
    }

    // MARK: - Menu

    @objc private func handleButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu(sender)
        } else {
            moveToDefault()
        }
    }

    private func showMenu(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if !store.folders.isEmpty {
            menu.addItem(withTitle: "Move Selection To", action: nil, keyEquivalent: "").isEnabled = false
            for folder in store.folders {
                let item = addItem(FileManager.default.displayName(atPath: folder), #selector(moveToFolder(_:)), to: menu)
                item.representedObject = folder
                item.toolTip = folder
                item.indentationLevel = 1
                item.state = folder == store.defaultFolder ? .on : .off
            }
        }
        addItem("Move Selection to Other Folder…", #selector(moveToOtherFolder), to: menu)
        menu.addItem(.separator())

        let undoTitle = lastMove.isEmpty ? "Undo Last Move" : "Undo Last Move (\(lastMove.count) item\(lastMove.count == 1 ? "" : "s"))"
        addItem(undoTitle, #selector(undoLastMove), to: menu).isEnabled = !lastMove.isEmpty
        menu.addItem(.separator())

        addItem("Settings…", #selector(openSettings), key: ",", to: menu)
        addItem("Quit OneHop", #selector(quit), key: "q", to: menu)

        // Attaching the menu only for this click keeps the left click free for moving.
        statusItem.menu = menu
        sender.performClick(nil)
        statusItem.menu = nil
    }

    @discardableResult
    private func addItem(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Moving

    private func moveToDefault() {
        guard let folder = store.defaultFolder else {
            openSettings()
            return
        }
        moveSelection(to: URL(fileURLWithPath: folder))
    }

    @objc private func moveToFolder(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? String else { return }
        moveSelection(to: URL(fileURLWithPath: folder))
    }

    @objc private func moveToOtherFolder() {
        // Read the selection first, because choosing a folder can take a while.
        guard let paths = selectedPaths(), let folder = FolderPicker.pick() else { return }
        move(paths, to: folder)
    }

    private func moveSelection(to folder: URL) {
        guard isUsable(folder), let paths = selectedPaths() else { return }
        move(paths, to: folder)
    }

    private func move(_ paths: [String], to folder: URL) {
        guard isUsable(folder) else { return }
        // A second click while a move is running must not move the same items twice.
        let busy = Set(activeOperations.flatMap { $0.items.map(\.source.path) })
        let items = MoveOperation.plan(paths: paths, destination: folder).filter { !busy.contains($0.source.path) }
        guard !items.isEmpty else { return }
        start(items, title: "Moving to \(FileManager.default.displayName(atPath: folder.path))", isUndo: false)
    }

    @objc private func undoLastMove() {
        let items = lastMove
        guard !items.isEmpty else { return }
        lastMove = []
        start(items, title: "Undoing last move", isUndo: true)
    }

    private func start(_ items: [PlannedMove], title: String, isUndo: Bool) {
        guard !quitWhenIdle else { return }
        let operation = MoveOperation(
            items: items,
            title: title,
            isUndo: isUndo,
            manager: progressController.manager,
            collisionHandler: Alerts.askAboutCollision(name:)
        )
        operation.completionBlock = { [weak self, unowned operation] in
            let result = operation.result
            let remaining = operation.remaining
            let id = ObjectIdentifier(operation)
            DispatchQueue.main.async { self?.finished(id, result: result, remaining: remaining, isUndo: isUndo) }
        }
        activeOperations.append(operation)
        moveQueue.addOperation(operation)
    }

    private func finished(_ id: ObjectIdentifier, result: MoveResult, remaining: [PlannedMove], isUndo: Bool) {
        activeOperations.removeAll { ObjectIdentifier($0) == id }
        if isUndo {
            // Keep what couldn't be undone, unless a newer move has taken its place.
            if lastMove.isEmpty { lastMove = remaining.filter { FileMover.itemExists(at: $0.source) } }
        } else if !result.undo.isEmpty {
            lastMove = result.undo
        }
        if quitWhenIdle && activeOperations.isEmpty { NSApp.terminate(nil) }
    }

    private func selectedPaths() -> [String]? {
        switch FinderIntegrator.getSelectedFilePaths() {
        case .success(let paths):
            return paths
        case .failure(.noSelection):
            Alerts.show(title: "No items selected", message: "Select files or folders in Finder, then try again.")
        case .failure(.notPermitted):
            Alerts.show(
                title: "OneHop can't access Finder",
                message: "Allow OneHop to control Finder in System Settings > Privacy & Security > Automation."
            )
        case .failure(.scriptError(let message)):
            Alerts.show(title: "The Finder selection couldn't be read", message: message)
        }
        return nil
    }

    private func isUsable(_ folder: URL) -> Bool {
        guard FileMover.isDirectory(folder) else {
            Alerts.show(
                title: "“\(folder.lastPathComponent)” isn't available",
                message: "The folder may have been moved or deleted, or its drive may be disconnected."
            )
            return false
        }
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            Alerts.show(title: "“\(folder.lastPathComponent)” is read-only", message: "You don't have permission to add items to this folder.")
            return false
        }
        return true
    }

    // MARK: - Settings

    @objc private func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(store: store) { [weak self] in self?.hotKey.setEnabled($0) ?? false }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "OneHop Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
