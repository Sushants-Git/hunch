import Foundation

/// A model a connection can use, as the menu shows it.
public struct ModelChoice: Codable, Hashable, Identifiable, Sendable {
    /// What the tool or API calls it.
    public let id: String
    public let name: String
    public var note: String

    public init(id: String, name: String, note: String = "") {
        self.id = id
        self.name = name
        self.note = note
    }
}

/// Turns each provider's own list of models into the short menu Hunch shows, best pick first.
/// Nobody should have to type a model's name.
public enum ModelList {
    private struct Listing: Decodable {
        struct Model: Decodable { let id: String; let display_name: String? }
        let data: [Model]
    }

    /// `GET /v1/models` from Anthropic.
    public static func anthropic(_ json: Data) -> [ModelChoice] {
        let all = ((try? JSONDecoder().decode(Listing.self, from: json))?.data ?? []).map { ModelChoice(id: $0.id, name: $0.display_name ?? $0.id) }
        return recommended(all) { $0.contains("sonnet") }
    }

    /// `GET /models` in OpenAI's format, which Google's Gemini also answers.
    public static func chat(_ json: Data, gemini: Bool) -> [ModelChoice] {
        let ids = ((try? JSONDecoder().decode(Listing.self, from: json))?.data ?? []).map { $0.id.replacing("models/", with: "") }
        let unwanted = gemini
            ? ["embedding", "image", "tts", "live", "audio", "robotics", "computer-use", "exp", "learnlm", "gemma", "aqa"]
            : ["audio", "realtime", "image", "tts", "transcribe", "search", "instruct", "codex", "chat-latest", "embedding", "moderation"]
        let kept = ids.filter { id in
            id.hasPrefix(gemini ? "gemini-" : "gpt-") && !unwanted.contains(where: id.contains)
                // Dated snapshots duplicate the plain names.
                && id.wholeMatch(of: /.*-(\d{4}-\d{2}-\d{2}|\d{3,4})/) == nil
        }
        let newest = Set(kept).sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { ModelChoice(id: $0, name: $0) }
        return recommended(newest) { id in
            gemini ? id.contains("flash") && !id.contains("lite") && !id.contains("preview") : id.contains("mini") || id.contains("luna")
        }
    }

    private struct Catalog: Decodable {
        struct Model: Decodable { let slug: String; let display_name: String?; let visibility: String?; let priority: Int? }
        let models: [Model]
    }

    /// `codex debug models`: what this ChatGPT account may use, in Codex's own order.
    public static func codex(_ json: Data) -> [ModelChoice] {
        let listed = ((try? JSONDecoder().decode(Catalog.self, from: json))?.models ?? []).filter { $0.visibility == "list" }
            .sorted { ($0.priority ?? .max) < ($1.priority ?? .max) }.map { ModelChoice(id: $0.slug, name: $0.display_name ?? $0.slug) }
        return recommended(listed) { _ in true }
    }

    /// Puts the first model that `fits` on top and marks it.
    private static func recommended(_ models: [ModelChoice], fits: (String) -> Bool) -> [ModelChoice] {
        var models = models
        guard !models.isEmpty else { return [] }
        var best = models.remove(at: models.firstIndex { fits($0.id) } ?? 0)
        best.note = "Recommended"
        return [best] + models
    }
}

/// The models Hunch offers before a provider has answered with its own list: exact versions, best pick first.
///
/// Names and ids are the ones marked "current" in T3 Code's model manifest (MIT, github.com/pingdotgg/t3code,
/// apps/server/src/provider/model-manifest.json, as updated 2026-12-21). The order and notes are Hunch's own:
/// picking a copy is a quick, small job, so the fast mid-size model comes first, not the biggest one.
public enum ModelCatalog {
    public static let claude: [ModelChoice] = [
        .init(id: "claude-sonnet-5-6", name: "Sonnet 5.6", note: "Recommended"),
        .init(id: "claude-haiku-5-5", name: "Haiku 5.5", note: "Faster"),
        .init(id: "claude-opus-5-6", name: "Opus 5.6"),
        .init(id: "claude-fable-5-2", name: "Fable 5.2"),
        .init(id: "claude-sonnet-5-5", name: "Sonnet 5.5"),
        .init(id: "claude-opus-5-5", name: "Opus 5.5"),
    ]

    public static let openai: [ModelChoice] = [
        .init(id: "gpt-6-luna", name: "GPT-6 Luna", note: "Recommended"),
        .init(id: "gpt-6.1-terra", name: "GPT-6.1 Terra"),
        .init(id: "gpt-6.2-sol", name: "GPT-6.2 Sol"),
        .init(id: "gpt-6.3-astra", name: "GPT-6.3 Astra"),
    ]

    public static let gemini: [ModelChoice] = [
        .init(id: "gemini-3.8-flash", name: "Gemini 3.8 Flash", note: "Recommended"),
        .init(id: "gemini-4-argon", name: "Gemini 4 Argon"),
        .init(id: "gemini-4-carbon", name: "Gemini 4 Carbon"),
    ]

    /// Older builds saved Claude Code's short names. Each maps to the version it meant.
    public static func current(for old: String) -> String? {
        ["sonnet": "claude-sonnet-5-6", "haiku": "claude-haiku-5-5", "opus": "claude-opus-5-6"][old]
    }
}
