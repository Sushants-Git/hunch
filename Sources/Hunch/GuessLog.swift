import Foundation

/// A short local record of the last guesses, for working out why one went wrong. Never leaves this Mac.
/// It holds what Hunch knew about the field and what the model answered, not the copies themselves.
enum GuessLog {
    static let file = ModelClient.supportFolder.appending(path: "log.txt")

    static func record(images: Bool, screenshot: Data?, fieldDescription: String, app: String, clipCount: Int, reply: String) {
        let entry = """
            \(Date.now.formatted(date: .omitted, time: .standard))  \(images ? "image key" : "text key")  app: \(app)
              screen picture: \(screenshot.map { "yes, \($0.count / 1024) KB" } ?? "NO (Screen Recording off, or no window found)")
              field info: \(fieldDescription.isEmpty ? "NONE (Accessibility off, or the app gave nothing)" : fieldDescription.replacing("\n", with: " | "))
              clips offered: \(clipCount)
              model said: \(reply.replacing("\n", with: " ").prefix(300))

            """
        let existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let lastLines = (existing + entry).split(separator: "\n", omittingEmptySubsequences: false).suffix(150)
        try? lastLines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
