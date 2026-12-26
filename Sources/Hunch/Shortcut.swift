import AppKit
import Carbon.HIToolbox

/// A key and the modifiers held with it.
struct Shortcut: Codable, Equatable {
    var key: Int
    /// Carbon modifier flags.
    var modifiers: Int
    /// What's printed on the key.
    var label: String

    static let text = Shortcut(key: kVK_ANSI_V, modifiers: optionKey, label: "V")
    static let image = Shortcut(key: kVK_ANSI_V, modifiers: optionKey | shiftKey, label: "V")

    var keys: [String] {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1) + [label]
    }
    var name: String { keys.joined() }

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

    /// The shortcut a key press spells.
    init(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) {
        key = Int(keyCode)
        modifiers = (flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0)
        let named = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                     kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                     kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        label = named[Int(keyCode)] ?? characters?.uppercased() ?? "?"
    }

    /// What earlier versions saved: one of three fixed choices.
    init?(old: String?) {
        switch old {
        case "optionV": self = .text
        case "controlV": self.init(key: kVK_ANSI_V, modifiers: controlKey, label: "V")
        case "commandShiftV": self.init(key: kVK_ANSI_V, modifiers: cmdKey | shiftKey, label: "V")
        default: return nil
        }
    }
}

extension UserDefaults {
    func shortcut(_ name: String) -> Shortcut? { data(forKey: name).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } }
    func set(_ shortcut: Shortcut, for name: String) { set(try? JSONEncoder().encode(shortcut), forKey: name) }
}

/// System-wide hotkeys. Dropping one gives the key back to other apps.
final class HotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var next: UInt32 = 1
    private static let handler: Void = {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            MainActor.assumeIsolated { HotKey.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }()

    private let id: UInt32
    private let ref: EventHotKeyRef

    init?(_ key: Int, _ modifiers: Int = 0, action: @escaping () -> Void) {
        _ = Self.handler
        id = Self.next
        Self.next += 1
        var ref: EventHotKeyRef?
        let hotKey = EventHotKeyID(signature: 0x484E_4348, id: id)  // HNCH
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKey, GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return nil }
        self.ref = ref
        Self.actions[id] = action
    }

    func release() {
        UnregisterEventHotKey(ref)
        Self.actions[id] = nil
    }
}
