import AppKit

enum Alerts {
    static func show(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    static func confirmQuit(activeMoves: Int) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = activeMoves == 1 ? "A move is still in progress" : "\(activeMoves) moves are still in progress"
        alert.informativeText = "Quitting cancels them. Items that haven't been moved yet stay where they are."
        alert.addButton(withTitle: "Keep Moving")
        alert.addButton(withTitle: "Cancel Moves and Quit")
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// Asks what to do about an existing item. Call it from a background thread.
    static func askAboutCollision(name: String) -> CollisionResponse {
        var response = CollisionResponse(decision: .skip)
        let done = DispatchSemaphore(value: 0)

        // A run loop block, unlike a main queue block, lets the main queue keep updating the progress of
        // other moves while the alert is open. The default mode makes simultaneous questions wait in line.
        RunLoop.main.perform(inModes: [.default]) {
            response = collisionAlert(name: name)
            done.signal()
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
        done.wait()
        return response
    }

    private static func collisionAlert(name: String) -> CollisionResponse {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "“\(name)” already exists"
        alert.informativeText = "Replacing moves the existing item to the Trash. On a drive without a Trash, it's deleted permanently."
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Skip")
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Apply to all conflicts in this move"

        let decision: CollisionDecision
        switch alert.runModal() {
        case .alertFirstButtonReturn: decision = .keepBoth
        case .alertSecondButtonReturn: decision = .skip
        case .alertThirdButtonReturn: decision = .replace
        default: decision = .cancel
        }
        return CollisionResponse(decision: decision, applyToAll: alert.suppressionButton?.state == .on)
    }
}
