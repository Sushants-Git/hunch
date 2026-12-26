import Foundation

/// A short local record of the last guesses, for working out why one went wrong. Never leaves this Mac.
/// It holds what Hunch knew about the field and what the model answered, not the copies themselves.
enum Journal {
    static let file = Brain.folder.appending(path: "log.txt")

    static func note(images: Bool, picture: Data?, focus: String, app: String, clips: Int, reply: String) {
        let entry = """
            \(Date.now.formatted(date: .omitted, time: .standard))  \(images ? "image key" : "text key")  app: \(app)
              screen picture: \(picture.map { "yes, \($0.count / 1024) KB" } ?? "NO (Screen Recording off, or no window found)")
              field info: \(focus.isEmpty ? "NONE (Accessibility off, or the app gave nothing)" : focus.replacing("\n", with: " | "))
              clips offered: \(clips)
              model said: \(reply.replacing("\n", with: " ").prefix(300))

            """
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let kept = (old + entry).split(separator: "\n", omittingEmptySubsequences: false).suffix(150).joined(separator: "\n")
        try? kept.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
