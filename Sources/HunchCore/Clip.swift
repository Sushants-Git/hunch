import Foundation
import Synchronization

public struct Clip: Codable, Equatable, Identifiable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case text(String)
        case image(png: Data, width: Int, height: Int)
    }

    public let id: UUID
    public let content: Content
    public let app: String
    public let date: Date

    public init(_ content: Content, app: String, date: Date = .now) {
        id = UUID()
        self.content = content
        self.app = app
        self.date = date
    }

    /// Looks like a password, key or token. The model is told that much and no more.
    public var isSecret: Bool {
        if case .text(let text) = content { Secrets.matches(text) } else { false }
    }

    public var isImage: Bool { if case .image = content { true } else { false } }

    public var title: String {
        switch content {
        case .image(_, let width, let height):
            return "Image, \(width) × \(height)"
        case .text(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isSecret { return trimmed.prefix(4) + "••••••••" }
            return trimmed.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }
}

public enum Secrets {
    private static let knownKeyPrefixes = [
        "sk-", "sk_", "pk_live", "rk_live", "ghp_", "gho_", "github_pat_", "glpat-", "xox", "AKIA", "AIza", "eyJ", "npm_",
    ]

    public struct Kind: Identifiable, Sendable {
        public let name: String
        public let example: String
        public var id: String { name }
    }

    public static let kinds = [
        Kind(name: "API keys and tokens", example: "sk-…  ghp_…  AKIA…  xoxb-…"),
        Kind(name: "Private keys", example: "-----BEGIN PRIVATE KEY-----"),
        Kind(name: "Passwords in config", example: "DB_PASSWORD=hunter2"),
        Kind(name: "Random-looking strings", example: "Tr0ub4dor&3xyz"),
    ]

    /// Nil when the pattern can be used.
    public static func problem(with pattern: String) -> String? {
        guard !pattern.trimmingCharacters(in: .whitespaces).isEmpty else { return "Type a pattern first" }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "That isn't a valid pattern" }
        // A pattern that can match the empty string matches every copy, and Hunch would have nothing left to paste.
        if regex.firstMatch(in: "", range: NSRange(location: 0, length: 0)) != nil { return "That would hide every copy" }
        return nil
    }

    /// The user's own patterns. Anything a pattern finds, anywhere in a copy, keeps that copy back.
    private static let customPatterns = Mutex<[NSRegularExpression]>([])

    public static func useCustomPatterns(_ patterns: [String]) {
        let compiled = patterns.filter { problem(with: $0) == nil }.compactMap { try? NSRegularExpression(pattern: $0) }
        customPatterns.withLock { $0 = compiled }
    }

    public static func matches(_ rawText: String) -> Bool {
        if looksLikeSecret(rawText) { return true }
        return matches(rawText, any: customPatterns.withLock { $0 })
    }

    public static func matches(_ rawText: String, any patterns: [NSRegularExpression]) -> Bool {
        guard !patterns.isEmpty else { return false }
        // Only the start of a very long copy is searched, so a slow pattern can't hold up a paste.
        let text = String(rawText.prefix(4000))
        let wholeText = NSRange(text.startIndex..., in: text)
        return patterns.contains { $0.firstMatch(in: text, range: wholeText) != nil }
    }

    /// A known key prefix, `PASSWORD=…`, or one long word mixing cases and digits.
    public static func looksLikeSecret(_ rawText: String) -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 16, knownKeyPrefixes.contains(where: text.hasPrefix) { return true }
        if text.contains("PRIVATE KEY-----") { return true }
        if ["SECRET=", "PASSWORD=", "API_KEY=", "TOKEN="].contains(where: text.contains) { return true }
        guard (12...200).contains(text.count) else { return false }
        var hasUppercase = false, hasLowercase = false, hasDigit = false, hasSymbol = false
        for scalar in text.unicodeScalars {
            switch scalar {
            case "A"..."Z": hasUppercase = true
            case "a"..."z": hasLowercase = true
            case "0"..."9": hasDigit = true
            case "-", "_": break
            // Spaces and these mean prose, a path, a link or an address.
            case "/", ".", "@", ":": return false
            case "!"..."~": hasSymbol = true
            default: return false
            }
        }
        return hasUppercase && hasLowercase && hasDigit && (hasSymbol || text.count >= 20)
    }
}

/// Recent copies, newest first.
public struct History: Equatable, Sendable {
    public static let limit = 100
    /// Images are big, so far fewer are kept.
    public static let imageLimit = 12
    public private(set) var clips: [Clip] = []

    public init(_ clips: [Clip] = []) { self.clips = Array(clips.prefix(Self.limit)) }

    /// Copying the same thing again moves it to the front.
    public mutating func add(_ clip: Clip) {
        if case .text(let text) = clip.content, text.allSatisfy(\.isWhitespace) { return }
        clips.removeAll { $0.content == clip.content }
        clips.insert(clip, at: 0)
        let imageIndices = clips.indices.filter { clips[$0].isImage }
        if imageIndices.count > Self.imageLimit { clips.remove(at: imageIndices[imageIndices.count - 1]) }
        if clips.count > Self.limit { clips.removeLast(clips.count - Self.limit) }
    }

    public mutating func forget() { clips = [] }

    /// What may be written to disk: recent text that doesn't look like a secret.
    public func savableClips(since cutoff: Date) -> [Clip] {
        clips.filter { clip in
            guard case .text = clip.content else { return false }
            return !clip.isSecret && clip.date >= cutoff
        }
    }
}
