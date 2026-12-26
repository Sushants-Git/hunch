import CryptoKit
import Foundation
import HunchCore

/// The saved history: one AES-GCM sealed file, with its key in the Keychain. 
enum Vault {
    private static let file = Brain.folder.appending(path: "history")
    static func save(_ clips: [Clip]) {
        guard let key = key(create: true), let plain = try? JSONEncoder().encode(clips),
              let sealed = try? AES.GCM.seal(plain, using: key).combined else { return }
        try? sealed.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func load() -> [Clip] {
        guard let sealed = try? Data(contentsOf: file), let key = key(create: false),
              let box = try? AES.GCM.SealedBox(combined: sealed), let plain = try? AES.GCM.open(box, using: key),
              let clips = try? JSONDecoder().decode([Clip].self, from: plain) else { return [] }
        return clips
    }

    static func erase() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try? FileManager.default.removeItem(at: file)
        Keychain.delete("history")
        cached = nil
    }

    private static var cached: SymmetricKey?

    private static func key(create: Bool) -> SymmetricKey? {
        if let cached { return cached }
        if let data = Keychain.read("history") {
            cached = SymmetricKey(data: data)
        } else if create {
            let new = SymmetricKey(size: .bits256)
            if Keychain.write(new.withUnsafeBytes { Data($0) }, to: "history") { cached = new }
        }
        return cached
    }
}
