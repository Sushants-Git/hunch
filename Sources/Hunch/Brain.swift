import Foundation
import HunchCore

/// How Hunch reaches a model: through an app the person is signed in to, or with their own API key.
enum Connection: String, CaseIterable, Identifiable {
    case claude, codex, key, openai, gemini
    var id: Self { self }
    static let apps: [Connection] = [.claude, .codex]
    static let keys: [Connection] = [.key, .openai, .gemini]
    var isKey: Bool { program == nil }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .key: "Anthropic"
        case .openai: "OpenAI"
        case .gemini: "Google Gemini"
        }
    }
    var detail: String {
        switch self {
        case .claude: "Uses your Claude plan"
        case .codex: "Uses your ChatGPT plan"
        case .key, .openai, .gemini: "Pay as you go"
        }
    }
    var company: String {
        switch self {
        case .claude, .key: "Anthropic"
        case .codex, .openai: "OpenAI"
        case .gemini: "Google"
        }
    }
    var program: String? { switch self { case .claude: "claude"; case .codex: "codex"; case .key, .openai, .gemini: nil } }
    /// Where to get it.
    var site: URL {
        let address = switch self {
        case .claude: "https://claude.com/product/claude-code"
        case .codex: "https://developers.openai.com/codex/cli"
        case .key: "https://platform.claude.com/keys/api-keys"
        case .openai: "https://platform.openai.com/api-keys"
        case .gemini: "https://aistudio.google.com/apikey"
        }
        return URL(string: address)!
    }

    // MARK: Keys

    /// Where this connection's key lives in the Keychain.
    var keyName: String { self == .key ? "anthropic-key" : "\(rawValue)-key" }
    var keyHint: String { switch self { case .key: "sk-ant-…"; case .openai: "sk-…"; default: "AIza…" } }

    /// What's obviously wrong with a pasted key. The provider has the final say.
    func complaint(about key: String) -> String? {
        let plain = key.count >= 20 && !key.contains(where: \.isWhitespace)
        switch self {
        case .key:
            if key.hasPrefix("sk-ant-admin") { return "That's an admin key. Create a normal API key instead." }
            return ClaudeAPI.looksLikeKey(key) ? nil : "That doesn't look like an Anthropic key. They start with sk-ant-"
        case .openai:
            if key.hasPrefix("sk-ant-") { return "That's an Anthropic key. Pick Anthropic above, or paste an OpenAI key." }
            return plain && key.hasPrefix("sk-") ? nil : "That doesn't look like an OpenAI key. They start with sk-"
        default: return plain ? nil : "That doesn't look like an API key."
        }
    }

    /// The chat address, for the providers that speak OpenAI's API.
    var chat: URL? {
        switch self {
        case .openai: URL(string: "https://api.openai.com/v1/chat/completions")
        case .gemini: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        default: nil
        }
    }

    typealias Choice = ModelChoice

    /// The models to offer before the provider has been asked for its own list. The first is the recommended one.
    var models: [Choice] {
        switch self {
        case .claude, .key: ModelCatalog.claude
        case .codex: [.init(id: "", name: "Codex default", note: "Recommended")]  // replaced by the account's own list
        case .openai: ModelCatalog.openai
        case .gemini: ModelCatalog.gemini
        }
    }

    var modelName: String {
        get { UserDefaults.standard.string(forKey: "model.\(rawValue)") ?? models[0].id }
        nonmutating set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "model.\(rawValue)") }
    }

    /// Apps opened from Finder don't get the shell's PATH, so look where these tools install themselves.
    var path: String? {
        guard let program else { return nil }
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin"]
            .map { "\($0)/\(program)" }.first(where: FileManager.default.isExecutableFile)
    }

    /// For pictures of the "not installed" state on a Mac that has everything.
    static var pretendMissing: Set<Connection> = []
    var isInstalled: Bool { isKey || (path != nil && !Self.pretendMissing.contains(self)) }
}

/// Asks the model, through whichever connection the person chose.
///
/// Starting `claude` takes a second or more, so one process waits, already started, for the next
/// question. Each answers once, which keeps pastes from remembering each other.
final class Brain {
    static let folder = URL.applicationSupportDirectory.appending(
        // The local test build keeps its own files, so it never touches the real app's.
        path: Bundle.main.bundleIdentifier?.hasSuffix(".local") == true ? "Hunch Local" : "Hunch", directoryHint: .isDirectory)

    var connection: Connection { didSet { if connection != oldValue { warm() } } }
    private var waiting: Run?
    private let web = URLSession(configuration: .ephemeral)

    init(connection: Connection) {
        self.connection = connection
        signal(SIGPIPE, SIG_IGN)  // a dead child should fail a write, not end the app
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    }

    /// Has the next Claude ready. Nothing else can wait for a question.
    func warm() {
        waiting?.stop()
        waiting = connection == .claude ? try? start(claudeArguments) : nil
    }

    func stop() { waiting?.stop(); waiting = nil }

    func ask(_ text: String, pictures: [Data] = []) async throws -> String {
        switch connection {
        case .claude: try await askClaude(text, pictures)
        case .codex: try await askCodex(text, pictures)
        case .key, .openai, .gemini: try await askAPI(text, pictures)
        }
    }

    // MARK: Claude Code

    private var claudeArguments: [String] {
        // No tools, MCP servers, settings or saved session: it can only look and answer.
        ["-p", "--model", connection.modelName, "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence", "--system-prompt", Guess.system]
    }

    private func askClaude(_ text: String, _ pictures: [Data]) async throws -> String {
        let question = try ClaudeStream.question(text, jpegs: pictures)
        var run = try waiting.flatMap { $0.isRunning ? $0 : nil } ?? start(claudeArguments)
        waiting = nil
        defer { if waiting == nil { warm() } }
        do { try await run.send(question) } catch {
            run = try start(claudeArguments)  // it died while waiting: one fresh try
            try await run.send(question)
        }
        return try await run.lines(within: .seconds(20)) { line in
            guard let result = ClaudeStream.result(in: line) else { return nil }
            if result.failed { throw Trouble.fromTool(result.text, name: Connection.claude.name) }
            return result.text
        }
    }

    // MARK: Which models

    /// The provider's own list of models, best pick first. Empty when it can't be had.
    func models() async -> [Connection.Choice] {
        switch connection {
        case .claude: return []  // its three names never change
        case .codex:
            guard let run = try? start(["debug", "models"]), let json = try? await run.everything(within: .seconds(20)) else { return [] }
            return ModelList.codex(json)
        case .key, .openai, .gemini:
            guard let key = Keychain.read(connection.keyName).map({ String(decoding: $0, as: UTF8.self) }), !key.isEmpty else { return [] }
            let address = connection.chat.map { $0.deletingLastPathComponent().deletingLastPathComponent().appending(path: "models") }
                ?? URL(string: "https://api.anthropic.com/v1/models?limit=100")!
            var request = URLRequest(url: address, timeoutInterval: 15)
            if connection == .key {
                request.setValue(key, forHTTPHeaderField: "x-api-key")
                request.setValue(ClaudeAPI.version, forHTTPHeaderField: "anthropic-version")
            } else {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            guard let (data, response) = try? await web.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
            return connection == .key ? ModelList.anthropic(data) : ModelList.chat(data, gemini: connection == .gemini)
        }
    }

    // MARK: Codex

    private func askCodex(_ text: String, _ pictures: [Data]) async throws -> String {
        var arguments = ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "-c", "model_reasoning_effort=low"]
        if !connection.modelName.isEmpty { arguments += ["-m", connection.modelName] }
        let name = UUID().uuidString
        let files = pictures.indices.map { Self.folder.appending(path: "look-\(name)-\($0).jpg") }
        defer { for file in files { try? FileManager.default.removeItem(at: file) } }
        for (file, jpeg) in zip(files, pictures) {
            guard FileManager.default.createFile(atPath: file.path, contents: jpeg, attributes: [.posixPermissions: 0o600]) else { throw Trouble.other("Couldn't hand the picture to Codex") }
            arguments += ["-i", file.path]
        }
        let run = try start(arguments + ["-"])
        try await run.send(Data("\(Guess.system)\n\n\(text)".utf8))
        // Codex prints only its final message on stdout, so any line there is the answer.
        return try await run.lines(within: .seconds(30)) { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
    }

    private func start(_ arguments: [String]) throws -> Run {
        guard let path = connection.path else { throw Trouble.missing(connection.name) }
        return try Run(path: path, arguments: arguments, folder: Self.folder, name: connection.name)
    }

    // MARK: API key

    private func askAPI(_ text: String, _ pictures: [Data]) async throws -> String {
        guard let key = Keychain.read(connection.keyName).map({ String(decoding: $0, as: UTF8.self) }), !key.isEmpty else { throw Trouble.noKey }
        let chat = connection.chat
        var request = URLRequest(url: chat ?? ClaudeAPI.url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if chat != nil {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.httpBody = try OpenAIAPI.body(model: connection.modelName, system: Guess.system, text: text, jpegs: pictures)
        } else {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(ClaudeAPI.version, forHTTPHeaderField: "anthropic-version")
            request.httpBody = try ClaudeAPI.body(model: connection.modelName, system: Guess.system, text: text, jpegs: pictures)
        }
        for attempt in 0..<2 {
            do {
                let (data, response) = try await web.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 { return try chat != nil ? OpenAIAPI.text(from: data) : ClaudeAPI.text(from: data) }
                let trouble = chat != nil ? OpenAIAPI.trouble(status: status, body: data) : ClaudeAPI.trouble(status: status, body: data)
                guard trouble == .busy, attempt == 0 else { throw trouble }
                try await Task.sleep(for: .milliseconds(600))  // busy servers usually clear: one more go
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw error.code == .timedOut ? Trouble.tooLong : Trouble.offline
            }
        }
        throw Trouble.busy
    }
}

/// One run of a command line tool.
private final class Run {
    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    private let name: String

    init(path: String, arguments: [String], folder: URL, name: String) throws {
        self.name = name
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(URL(filePath: path).deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = environment
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, errors)
        do { try process.run() } catch { throw Trouble.missing(name) }
    }

    var isRunning: Bool { process.isRunning }
    func stop() { if process.isRunning { process.terminate() } }

    func send(_ data: Data) async throws { try await Self.write(data, to: input.fileHandleForWriting) }

    /// A picture is bigger than the pipe, so this blocks until the tool reads it: keep it off the main thread.
    @concurrent private static func write(_ data: Data, to handle: FileHandle) async throws {
        try handle.write(contentsOf: data)
        try handle.close()
    }

    /// Everything the tool prints, for commands that answer and exit.
    func everything(within limit: Duration) async throws -> Data {
        try? input.fileHandleForWriting.close()
        let alarm = Task {
            try await Task.sleep(for: limit)
            stop()
        }
        defer { alarm.cancel(); stop() }
        var text = ""
        for try await line in output.fileHandleForReading.bytes.lines { text += line + "\n" }
        return Data(text.utf8)
    }

    /// The first line `pick` accepts. Stops the tool when done, cancelled, or out of time.
    func lines(within limit: Duration, _ pick: (String) throws -> String?) async throws -> String {
        var late = false
        let alarm = Task {
            try await Task.sleep(for: limit)
            late = true
            stop()
        }
        defer { alarm.cancel(); stop() }
        return try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                if let found = try pick(line) { return found }
            }
            try Task.checkCancellation()
            if late { throw Trouble.tooLong }
            let said = String(decoding: (try? errors.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
            throw Trouble.fromTool(said, name: name)
        } onCancel: { [process] in process.terminate() }
    }
}
