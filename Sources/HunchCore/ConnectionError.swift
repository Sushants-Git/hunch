import Foundation

public enum ConnectionError: Error, Equatable, Sendable {
    case toolNotInstalled(String)
    case signedOut(String)
    case usageLimit, noKey, badKey, noCredit, offline, busy, timedOut
    /// Carries the name of whoever asked for the model, to say so in the message.
    case modelUnavailable(String)
    case other(String)

    public var message: String {
        switch self {
        case .toolNotInstalled(let tool): "\(tool) isn't installed"
        case .signedOut(let tool): "Sign in to \(tool) first"
        case .usageLimit: "You've hit your usage limit"
        case .noKey: "Add your API key in Settings"
        case .badKey: "Your API key was not accepted"
        case .noCredit: "No credit left on your API key"
        case .offline: "No internet connection"
        case .busy: "The model is busy, try again"
        case .timedOut: "Took too long, try again"
        case .modelUnavailable: "This model isn't available to you"
        case .other(let description): description
        }
    }

    public var howToFix: String {
        switch self {
        case .toolNotInstalled(let tool):
            "\(tool) isn't on this Mac. Install it and sign in, or pick another way to connect."
        case .signedOut(let tool):
            "\(tool) is installed but not signed in. Open Terminal, run it once and sign in, then try again."
        case .usageLimit: "This account has hit its usage limit. Wait for it to reset, or connect another way."
        case .noKey: "Paste an API key to connect."
        case .badKey: "That key was not accepted. Check you copied all of it, or create a new one."
        case .noCredit: "This key's account has no credit left. Add credit, or connect another way."
        case .offline: "Can't reach the internet. Check your connection and try again."
        case .busy: "The model is busy right now. Try again in a moment."
        case .timedOut: "No answer in time. Try again."
        case .modelUnavailable(let requester): "\(requester) asked for a model this account can't use. Pick another model below."
        case .other(let description): description
        }
    }

    /// True when trying again won't help until the person changes something.
    public var needsSetup: Bool {
        switch self {
        case .toolNotInstalled, .signedOut, .noKey, .badKey, .noCredit, .modelUnavailable: true
        case .usageLimit, .offline, .busy, .timedOut, .other: false
        }
    }

    public static func fromToolOutput(_ output: String, toolName: String) -> ConnectionError {
        let text = output.lowercased()
        func mentions(_ phrases: String...) -> Bool { phrases.contains(where: text.contains) }
        let modelProblems = ["not supported", "not found", "does not exist", "not available", "invalid model", "no access"]
        if mentions("model"), modelProblems.contains(where: text.contains) { return .modelUnavailable(toolName) }
        if mentions("usage limit", "rate limit", "limit reached", "quota") { return .usageLimit }
        if mentions("/login", "log in", "logged in", "login", "api key", "unauthorized", "authenticat", "401") {
            return .signedOut(toolName)
        }
        if mentions("enotfound", "fetch failed", "network", "econnrefused", "offline", "connection error") { return .offline }
        if mentions("overloaded", "529") { return .busy }
        let lastLine = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return .other(lastLine.isEmpty ? "\(toolName) stopped without answering" : tidy(lastLine))
    }

    /// A tool's own error line, made fit to show: no "ERROR:" prefix, and never cut mid-word.
    public static func tidy(_ line: String, limit: Int = 110) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        for prefix in ["ERROR:", "Error:", "error:"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        guard text.count > limit else { return text }
        let truncated = text.prefix(limit)
        return (truncated.lastIndex(of: " ").map { String(truncated[..<$0]) } ?? String(truncated)) + "…"
    }
}

public enum ClaudeAPI {
    public static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let version = "2026-10-21"

    /// A valid key's shape. The API has the final say; this only catches pasting the wrong thing.
    public static func looksLikeKey(_ text: String) -> Bool {
        text.hasPrefix("sk-ant-") && !text.hasPrefix("sk-ant-admin") && text.count >= 40 && !text.contains(where: \.isWhitespace)
    }

    public static func body(model: String, system: String, text: String, jpegs: [Data]) throws -> Data {
        var content: [[String: Any]] = []
        for jpeg in jpegs {
            let source = ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]
            content.append(["type": "image", "source": source])
        }
        content.append(["type": "text", "text": text])
        return try JSONSerialization.data(withJSONObject: [
            "model": model, "max_tokens": 2000, "system": system,
            // A quick pick, not an essay: the lowest effort answers fastest.
            "output_config": ["effort": "low"],
            "messages": [["role": "user", "content": content]],
        ] as [String: Any])
    }

    private struct Reply: Decodable {
        struct Block: Decodable { let type: String; let text: String? }
        let content: [Block]
        let stop_reason: String?
    }

    public static func text(from data: Data) throws(ConnectionError) -> String {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw .other("Got a muddled answer, try again")
        }
        if reply.stop_reason == "refusal" { throw .other("The model declined this one") }
        return reply.content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
    }

    private struct Failure: Decodable {
        struct Details: Decodable { let error_code: String? }
        struct Inner: Decodable { let type: String?; let message: String?; let details: Details? }
        let error: Inner
    }

    public static func error(status: Int, body: Data) -> ConnectionError {
        let failure = (try? JSONDecoder().decode(Failure.self, from: body))?.error
        let message = failure?.message ?? ""
        switch (status, failure?.type) {
        case (401, _), (_, "authentication_error"): return .badKey
        case (402, _), (_, "billing_error"): return .noCredit
        case (400, _) where message.lowercased().contains("credit balance"): return .noCredit
        case (403, _): return .other("This key isn't allowed to use that model")
        case (404, _): return .other("This key can't use that model")
        case (413, _): return .other("That window was too big to send")
        case (429, _): return failure?.details?.error_code == "enforced_spend_limit_reached" ? .noCredit : .usageLimit
        case (500..., _): return .busy
        default: return .other(message.isEmpty ? "Something went wrong (\(status))" : ConnectionError.tidy(message))
        }
    }
}

/// The chat API that OpenAI defined and Google's Gemini also speaks.
public enum OpenAIAPI {
    public static func body(model: String, system: String, text: String, jpegs: [Data]) throws -> Data {
        var content: [[String: Any]] = jpegs.map {
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\($0.base64EncodedString())"]]
        }
        content.append(["type": "text", "text": text])
        return try JSONSerialization.data(withJSONObject: [
            "model": model, "reasoning_effort": "low",
            "messages": [["role": "system", "content": system], ["role": "user", "content": content]],
        ] as [String: Any])
    }

    private struct Reply: Decodable {
        struct Message: Decodable { let content: String?; let refusal: String? }
        struct Choice: Decodable { let message: Message }
        let choices: [Choice]
    }

    public static func text(from data: Data) throws(ConnectionError) -> String {
        guard let message = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first?.message else {
            throw .other("Got a muddled answer, try again")
        }
        if let refusal = message.refusal, !refusal.isEmpty { throw .other("The model declined this one") }
        return message.content ?? ""
    }

    private struct Failure: Decodable {
        struct Inner: Decodable { let message: String?; let code: String?; let status: String? }
        let error: Inner
    }

    public static func error(status: Int, body: Data) -> ConnectionError {
        // Google wraps the same error in a list.
        let failure = (try? JSONDecoder().decode(Failure.self, from: body))?.error
            ?? (try? JSONDecoder().decode([Failure].self, from: body))?.first?.error
        let message = failure?.message ?? ""
        let lowercasedMessage = message.lowercased()
        switch status {
        case 401: return .badKey
        case 400 where lowercasedMessage.contains("api key"), 403 where lowercasedMessage.contains("api key"): return .badKey
        case 403: return .other("This key isn't allowed to use that model")
        case 404: return .modelUnavailable("Hunch")
        case 400 where lowercasedMessage.contains("model"): return .modelUnavailable("Hunch")
        case 413: return .other("That window was too big to send")
        case 429: return failure?.code == "insufficient_quota" || lowercasedMessage.contains("billing") ? .noCredit : .usageLimit
        case 500...: return .busy
        default: return .other(message.isEmpty ? "Something went wrong (\(status))" : ConnectionError.tidy(message))
        }
    }
}
