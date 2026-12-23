import AppKit
import Carbon.HIToolbox

/// A global shortcut registered with Carbon, which needs no permission: control-backtick
/// for the panel, Escape while presenting.
@MainActor
final class HotKey {
    private let id: UInt32
    private let key: Int
    private let modifiers: Int
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    nonisolated(unsafe) private static var actions: [UInt32: () -> Void] = [:]

    /// `id` tells the app's shortcuts apart.
    init(id: UInt32 = 1, key: Int = kVK_ANSI_Grave, modifiers: Int = controlKey) {
        self.id = id
        self.key = key
        self.modifiers = modifiers
    }

    func register(_ action: @escaping @MainActor () -> Void) {
        unregister()
        Self.actions[id] = { MainActor.assumeIsolated { action() } }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            // Another shortcut's: its own handler takes it.
            guard pressed.id == UInt32(UInt(bitPattern: data)) else { return OSStatus(eventNotHandledErr) }
            let id = pressed.id
            DispatchQueue.main.async { HotKey.actions[id]?() }
            return noErr
        }, 1, &spec, UnsafeMutableRawPointer(bitPattern: UInt(id)), &handler)
        let hotKeyID = EventHotKeyID(signature: OSType(0x4C4B494C), id: id)
        RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &reference)
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
        Self.actions[id] = nil
    }
}
