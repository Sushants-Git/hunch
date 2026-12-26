import Foundation
import Security

/// Small secrets, kept by macOS.
enum Keychain {
    private static func item(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier ?? "tech.sushant.hunch", kSecAttrAccount: name]
    }

    /// Reads without ever showing macOS's password prompt, unless `ask` is true. A prompt nobody
    /// expected looks like an attack, so Hunch explains first and only then asks.
    static func read(_ name: String, ask: Bool = false) -> Data? {
        var found: CFTypeRef?
        let query = item(name).merging([kSecReturnData: true]) { $1 }
        if !ask { SecKeychainSetUserInteractionAllowed(false) }
        defer { if !ask { SecKeychainSetUserInteractionAllowed(true) } }
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    /// True when the entry is there but macOS wants the person's say-so before Hunch may read it.
    /// That happens when a different build of Hunch saved it.
    static func isLocked(_ name: String) -> Bool {
        var found: CFTypeRef?
        let there = SecItemCopyMatching(item(name).merging([kSecReturnAttributes: true]) { $1 } as CFDictionary, &found) == errSecSuccess
        return there && read(name) == nil
    }

    /// Lets macOS ask for the entry, then saves it again as this build's own. "Allow" only covers a single
    /// read, so without this the entry would be locked again a moment later unless they chose "Always Allow".
    @discardableResult static func adopt(_ name: String) -> Bool {
        guard let data = read(name, ask: true) else { return false }
        write(data, to: name)
        return true
    }

    @discardableResult static func write(_ data: Data, to name: String) -> Bool {
        SecItemDelete(item(name) as CFDictionary)
        return SecItemAdd(item(name).merging([kSecValueData: data]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ name: String) { SecItemDelete(item(name) as CFDictionary) }
}
