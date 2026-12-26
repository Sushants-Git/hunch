import Foundation
import Testing
@testable import HunchCore

private func clip(_ text: String, app: String = "Safari") -> Clip { Clip(.text(text), app: app) }

@Suite struct HistoryTests {
    @Test func `copying again moves a clip up instead of duplicating it`() {
        var history = History()
        for text in ["a", "b", "a", " \n"] { history.add(clip(text)) }
        #expect(history.clips.map(\.title) == ["a", "b"])
    }

    @Test func `history is capped`() {
        var history = History()
        for number in 0..<150 { history.add(clip("clip \(number)")) }
        #expect(history.clips.count == History.limit)
        #expect(history.clips.first?.title == "clip 149")
    }

    @Test func `only the newest few images are kept, and text is left alone`() {
        var history = History()
        history.add(clip("text"))
        for i in 0..<20 { history.add(Clip(.image(png: Data([UInt8(i)]), width: i, height: 1), app: "")) }
        #expect(history.clips.count { $0.isImage } == History.imageLimit)
        #expect(history.clips.first?.title == "Image, 19 × 1" && history.clips.last?.title == "text")
    }

    @Test func `the image question lists each image in order`() {
        let images = [
            Clip(.image(png: Data([1]), width: 800, height: 600), app: "Safari"),
            Clip(.image(png: Data([2]), width: 40, height: 40), app: "Figma"),
        ]
        let prompt = Guess.imagePrompt(clips: images, app: "Slack", focus: "", hasPicture: true)
        #expect(prompt.contains(#"{"copied":"0s ago","from":"Safari","id":0,"size":"800x600"}"#))
        #expect(prompt.contains(#""id":1"#) && prompt.contains("first picture"))
        #expect(Guess.imagePrompt(clips: images, app: "Slack", focus: "", hasPicture: false).contains("no picture of their screen"))
        #expect(Guess.age(.now.addingTimeInterval(-200), now: .now) == "3m")
    }

    @Test func `secrets, images and old copies are never saved`() {
        let old = Clip(.text("old"), app: "", date: .now.addingTimeInterval(-9 * 86400))
        let image = Clip(.image(png: Data([1]), width: 1, height: 1), app: "")
        let history = History([clip("ghp_abcdefghijklmnop1234"), image, clip("keep"), old])
        #expect(history.savableClips(since: .now.addingTimeInterval(-7 * 86400)).map(\.title) == ["keep"])
    }
}

@Suite struct SecretTests {
    @Test(arguments: ["sk-ant-REDACTED-0000", "ghp_abcdefghijklmnop1234", "Tr0ub4dor&3xyz", "export DB_PASSWORD=hunter2"])
    func `spots secrets`(text: String) { #expect(Secrets.matches(text)) }

    @Test(arguments: [
        "sam@example.com", "https://github.com/Acme/Repo123/pull/42", "See you at 5pm on Friday, Sam", "hello",
        "नमस्ते दोस्तों 123",
    ])
    func `leaves ordinary text alone`(text: String) { #expect(!Secrets.matches(text)) }

    @Test func `your own patterns keep copies back too`() throws {
        let orders = [try NSRegularExpression(pattern: #"ORD-\d{4}"#)]
        #expect(Secrets.matches("Ref ORD-2291 for Sam", any: orders))
        #expect(!Secrets.matches("Ref for Sam", any: orders))
        #expect(!Secrets.matches("ORD-2291", any: []))
    }

    @Test(arguments: ["", "  ", "(", ".*", "a?"])
    func `turns down patterns that are broken or would hide everything`(pattern: String) { #expect(Secrets.problem(with: pattern) != nil) }

    @Test func `accepts a sensible pattern`() { #expect(Secrets.problem(with: #"^ORD-\d+"#) == nil) }

    @Test func `a secret never reaches the prompt or the screen in full`() {
        let secret = clip("ghp_abcdefghijklmnop1234")
        let prompt = Guess.prompt(clips: [secret, clip("sam@example.com")], app: "Safari", focus: "", hasPicture: true)
        #expect(!prompt.contains("abcdef") && prompt.contains("hidden") && prompt.contains("sam@example.com"))
        #expect(!secret.title.contains("abcdef"))
    }
}

@Suite struct GuessTests {
    @Test func `reads the answer out of chatter and drops bad ids`() {
        let reply = "Sure! ```json\n{\"picks\":[1,9,1,0],\"sure\":91,\"why\":\"email\"}\n```"
        #expect(Guess.parse(reply, clipCount: 3) == .init(picks: [1, 0], confidence: 91, reason: "email"))
    }

    @Test(arguments: ["no idea", "{\"picks\":\"x\"}", "}{", ""])
    func `gives up on nonsense`(reply: String) { #expect(Guess.parse(reply, clipCount: 3) == nil) }

    @Test func `only pastes by itself when sure, in the same app, and not a secret`() {
        let clips = [clip("sam@example.com"), clip("ghp_abcdefghijklmnop1234")]
        func decision(_ picks: [Int], _ confidence: Int, _ sameApp: Bool) -> Guess.Decision {
            Guess.decide(.init(picks: picks, confidence: confidence, reason: ""), clips: clips, sameApp: sameApp)
        }
        #expect(decision([0], 95, true) == .paste(clips[0], others: []))
        #expect(decision([0], 95, false) == .choose([clips[0]]))
        #expect(decision([0], 60, true) == .choose([clips[0]]))
        #expect(decision([1], 99, true) == .choose([clips[1]]))
        #expect(decision([], 99, true) == .nothing)
    }

    @Test func `reads claude's result lines`() throws {
        #expect(ClaudeStream.result(in: #"{"type":"system"}"#) == nil)
        let good = try #require(ClaudeStream.result(in: #"{"type":"result","is_error":false,"result":"{}"}"#))
        #expect(good.text == "{}" && !good.failed)
        let bad = try #require(ClaudeStream.result(in: #"{"type":"result","is_error":true,"result":"limit"}"#))
        #expect(bad.failed)
    }
}

@Suite struct ConnectionErrorTests {
    @Test(arguments: [
        ("Invalid API key · Please run /login", ConnectionError.signedOut("Claude Code")),
        ("ERROR: You've hit your usage limit. Try again at 3:38 AM.", .usageLimit),
        ("TypeError: fetch failed", .offline),
        ("", .other("Claude Code stopped without answering")),
    ])
    func `reads what the tools say when they fail`(output: String, expected: ConnectionError) {
        #expect(ConnectionError.fromToolOutput(output, toolName: "Claude Code") == expected)
    }

    @Test(arguments: [
        (401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#, ConnectionError.badKey),
        (400, #"{"type":"error","error":{"type":"invalid_request_error","message":"Your credit balance is too low to access the API."}}"#, .noCredit),
        (402, #"{"type":"error","error":{"type":"billing_error","message":"x"}}"#, .noCredit),
        (429, #"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#, .usageLimit),
        (429, #"{"type":"error","error":{"type":"rate_limit_error","message":"x","details":{"error_code":"enforced_spend_limit_reached"}}}"#, .noCredit),
        (529, #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#, .busy),
        (502, "<html>bad gateway</html>", .busy),
    ])
    func `reads the API's errors`(status: Int, body: String, expected: ConnectionError) {
        #expect(ClaudeAPI.error(status: status, body: Data(body.utf8)) == expected)
    }

    @Test func `reads the API's answer, skipping thinking, and spots a refusal`() throws {
        let good = #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"{\"picks\":[0]}"}],"stop_reason":"end_turn"}"#
        #expect(try ClaudeAPI.text(from: Data(good.utf8)) == #"{"picks":[0]}"#)
        #expect(throws: ConnectionError.self) { try ClaudeAPI.text(from: Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8)) }
    }

    @Test func `the request carries the picture and the question`() throws {
        let body = try ClaudeAPI.body(model: "claude-haiku-5-5", system: "s", text: "q", jpegs: [Data([1, 2, 3])])
        let json = String(decoding: body, as: UTF8.self)
        #expect(json.contains("AQID") && json.contains("claude-haiku-5-5") && !json.contains("temperature"))
    }

    @Test(arguments: [
        ("sk-ant-api03-" + String(repeating: "a", count: 40), true),
        ("sk-ant-admin01-" + String(repeating: "a", count: 40), false),
        ("sk-proj-" + String(repeating: "a", count: 40), false),
        ("hello", false),
    ])
    func `spots a pasted key of the wrong kind`(text: String, isValid: Bool) { #expect(ClaudeAPI.looksLikeKey(text) == isValid) }
}

@Suite struct `Model lists` {
    @Test func `openai keeps chat models and recommends the newest mini`() {
        let json = Data(#"{"data":[{"id":"gpt-5.4"},{"id":"gpt-5.4-mini"},{"id":"gpt-5.4-mini-2026-03-17"},{"id":"gpt-5-mini"},{"id":"gpt-realtime"},{"id":"text-embedding-3-small"},{"id":"gpt-image-2"}]}"#.utf8)
        let models = ModelList.chat(json, gemini: false)
        #expect(models.map(\.id) == ["gpt-5.4-mini", "gpt-5.4", "gpt-5-mini"])
        #expect(models[0].note == "Recommended")
    }

    @Test func `gemini drops the models prefix and recommends flash`() {
        let json = Data(#"{"data":[{"id":"models/gemini-3.6-pro"},{"id":"models/gemini-3.6-flash"},{"id":"models/gemini-3.6-flash-lite"},{"id":"models/gemini-embedding-001"},{"id":"models/gemini-3.6-flash-001"}]}"#.utf8)
        #expect(ModelList.chat(json, gemini: true).map(\.id) == ["gemini-3.6-flash", "gemini-3.6-pro", "gemini-3.6-flash-lite"])
    }

    @Test func `codex offers only what the account may use`() {
        let json = Data(#"{"models":[{"slug":"gpt-reserve","display_name":"GPT-Reserve","visibility":"hide","priority":1},{"slug":"gpt-5.6-luna","display_name":"GPT-5.6-Luna","visibility":"list","priority":4},{"slug":"gpt-6-luna","display_name":"GPT-6-Luna","visibility":"list","priority":2}]}"#.utf8)
        let models = ModelList.codex(json)
        #expect(models.map(\.id) == ["gpt-6-luna", "gpt-5.6-luna"])
        #expect(models[0].note == "Recommended")
    }

    @Test func `anthropic recommends sonnet`() {
        let json = Data(#"{"data":[{"id":"claude-opus-5-6","display_name":"Claude Opus 5.6"},{"id":"claude-sonnet-5-6","display_name":"Claude Sonnet 5.6"}]}"#.utf8)
        #expect(ModelList.anthropic(json).first?.name == "Claude Sonnet 5.6")
        #expect(ModelList.anthropic(Data("nonsense".utf8)).isEmpty)
    }

    @Test func `the built-in lists name exact versions and lead with the recommended one`() {
        for list in [ModelCatalog.claude, ModelCatalog.openai, ModelCatalog.gemini] {
            #expect(list.first?.note == "Recommended")
            #expect(list.dropFirst().allSatisfy { $0.note != "Recommended" })
            #expect(list.allSatisfy { $0.name.contains(/\d/) && $0.id.contains(/\d/) })
            #expect(Set(list.map(\.id)).count == list.count)
        }
        #expect(ModelCatalog.currentID(forLegacyName: "sonnet") == "claude-sonnet-5-6")
        #expect(ModelCatalog.currentID(forLegacyName: "claude-opus-5-6") == nil)
    }
}
