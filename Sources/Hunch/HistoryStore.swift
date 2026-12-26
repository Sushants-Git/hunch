import CryptoKit
import Foundation
import HunchCore

/// The saved history: one AES-GCM sealed file, with its key in the Keychain.
enum HistoryStore {
    private static let file = ModelClient.supportFolder.appending(path: "history")
    private static let keychainAccount = "history"

    static func save(_ clips: [Clip]) {
        guard let key = encryptionKey(createIfMissing: true), let plaintext = try? JSONEncoder().encode(clips),
              let sealed = try? AES.GCM.seal(plaintext, using: key).combined else { return }
        try? sealed.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func load() -> [Clip] {
        guard let sealed = try? Data(contentsOf: file), let key = encryptionKey(createIfMissing: false),
              let box = try? AES.GCM.SealedBox(combined: sealed), let plaintext = try? AES.GCM.open(box, using: key),
              let clips = try? JSONDecoder().decode([Clip].self, from: plaintext) else { return [] }
        return clips
    }

    static func erase() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try? FileManager.default.removeItem(at: file)
        Keychain.delete(keychainAccount)
        cachedKey = nil
    }

    private static var cachedKey: SymmetricKey?

    private static func encryptionKey(createIfMissing: Bool) -> SymmetricKey? {
        if let cachedKey { return cachedKey }
        if let data = Keychain.read(keychainAccount) {
            cachedKey = SymmetricKey(data: data)
        } else if createIfMissing {
            let newKey = SymmetricKey(size: .bits256)
            if Keychain.write(newKey.withUnsafeBytes { Data($0) }, to: keychainAccount) { cachedKey = newKey }
        }
        return cachedKey
    }
}
