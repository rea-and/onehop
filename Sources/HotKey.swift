import AppKit
import Carbon.HIToolbox

/// The optional system-wide shortcut ⌃⌥⌘M. Carbon hot keys need no Accessibility permission.
final class HotKey {
    static let label = "⌃⌥⌘M"
    static let enabledKey = "hotKeyEnabled"

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(action: @escaping () -> Void) {
        self.action = action
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        setEnabled(false)
        if let handler { RemoveEventHandler(handler) }
    }

    /// Returns false when the shortcut couldn't be registered.
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard enabled else { return true }
        let id = EventHotKeyID(signature: 0x4F48_4F50 /* OHOP */, id: 1)
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        return RegisterEventHotKey(UInt32(kVK_ANSI_M), modifiers, id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }
}
