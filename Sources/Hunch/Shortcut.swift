import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    /// The virtual key code.
    var key: Int
    /// Carbon modifier flags.
    var modifiers: Int
    var label: String

    static let text = Shortcut(key: kVK_ANSI_V, modifiers: optionKey, label: "V")
    static let image = Shortcut(key: kVK_ANSI_V, modifiers: optionKey | shiftKey, label: "V")

    /// One label per key to press, modifiers first: ["⌥", "V"].
    var keyLabels: [String] {
        let modifierSymbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return modifierSymbols.filter { modifiers & $0.0 != 0 }.map(\.1) + [label]
    }

    var name: String { keyLabels.joined() }

    /// Why this can't be a system-wide shortcut, if it can't.
    var problem: String? {
        if modifiers & (optionKey | controlKey) != 0 { return nil }
        if modifiers & cmdKey != 0, modifiers & shiftKey != 0 { return nil }
        return "Hold ⌥ or ⌃ with it, or ⇧⌘"
    }

    init(key: Int, modifiers: Int, label: String) {
        self.key = key
        self.modifiers = modifiers
        self.label = label
    }

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) {
        key = Int(keyCode)
        modifiers = (flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0)
        let namedKeys = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        label = namedKeys[Int(keyCode)] ?? characters?.uppercased() ?? "?"
    }

    /// What earlier versions saved: one of three fixed choices.
    init?(legacyName: String?) {
        switch legacyName {
        case "optionV": self = .text
        case "controlV": self.init(key: kVK_ANSI_V, modifiers: controlKey, label: "V")
        case "commandShiftV": self.init(key: kVK_ANSI_V, modifiers: cmdKey | shiftKey, label: "V")
        default: return nil
        }
    }
}

extension UserDefaults {
    func shortcut(_ name: String) -> Shortcut? {
        data(forKey: name).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    func set(_ shortcut: Shortcut, for name: String) { set(try? JSONEncoder().encode(shortcut), forKey: name) }
}

/// A system-wide hotkey. Releasing it gives the key back to other apps.
final class HotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static let eventHandler: Void = {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            MainActor.assumeIsolated { HotKey.actions[hotKeyID.id]?() }
            return noErr
        }, 1, &eventType, nil, nil)
    }()

    private let id: UInt32
    private let registration: EventHotKeyRef

    /// Nil when another app already holds this key.
    init?(_ key: Int, _ modifiers: Int = 0, action: @escaping () -> Void) {
        _ = Self.eventHandler
        id = Self.nextID
        Self.nextID += 1
        var registration: EventHotKeyRef?
        // The signature spells "HNCH".
        let hotKeyID = EventHotKeyID(signature: 0x484E_4348, id: id)
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &registration) == noErr,
              let registration else { return nil }
        self.registration = registration
        Self.actions[id] = action
    }

    func release() {
        UnregisterEventHotKey(registration)
        Self.actions[id] = nil
    }
}
