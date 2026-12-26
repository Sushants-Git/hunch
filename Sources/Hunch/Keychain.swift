import Foundation
import Security

enum Keychain {
    private static func query(for account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Bundle.main.bundleIdentifier ?? "tech.sushant.hunch",
            kSecAttrAccount: account,
        ]
    }

    /// Reads without ever showing macOS's password prompt, unless `allowPrompt` is true. A prompt nobody
    /// expected looks like an attack, so Hunch explains first and only then asks.
    static func read(_ account: String, allowPrompt: Bool = false) -> Data? {
        var result: CFTypeRef?
        let query = query(for: account).merging([kSecReturnData: true]) { $1 }
        if !allowPrompt { SecKeychainSetUserInteractionAllowed(false) }
        defer { if !allowPrompt { SecKeychainSetUserInteractionAllowed(true) } }
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }

    /// True when the entry is there but macOS wants the person's say-so before Hunch may read it.
    /// That happens when a different build of Hunch saved it.
    static func isLocked(_ account: String) -> Bool {
        var result: CFTypeRef?
        let attributesQuery = query(for: account).merging([kSecReturnAttributes: true]) { $1 }
        let exists = SecItemCopyMatching(attributesQuery as CFDictionary, &result) == errSecSuccess
        return exists && read(account) == nil
    }

    /// Lets macOS ask for the entry, then saves it again as this build's own. "Allow" only covers a single
    /// read, so without this the entry would be locked again a moment later unless they chose "Always Allow".
    @discardableResult static func adopt(_ account: String) -> Bool {
        guard let data = read(account, allowPrompt: true) else { return false }
        write(data, to: account)
        return true
    }

    @discardableResult static func write(_ data: Data, to account: String) -> Bool {
        SecItemDelete(query(for: account) as CFDictionary)
        return SecItemAdd(query(for: account).merging([kSecValueData: data]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) { SecItemDelete(query(for: account) as CFDictionary) }
}
