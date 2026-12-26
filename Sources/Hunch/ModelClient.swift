import Foundation
import HunchCore

enum Connection: String, CaseIterable, Identifiable {
    // The raw values are saved in UserDefaults and used in Keychain names. "key" is the Anthropic API key.
    case claude, codex, anthropic = "key", openai, gemini

    var id: Self { self }
    static let apps: [Connection] = [.claude, .codex]
    static let apiKeyProviders: [Connection] = [.anthropic, .openai, .gemini]
    var usesAPIKey: Bool { executableName == nil }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .gemini: "Google Gemini"
        }
    }

    var planDescription: String {
        switch self {
        case .claude: "Uses your Claude plan"
        case .codex: "Uses your ChatGPT plan"
        case .anthropic, .openai, .gemini: "Pay as you go"
        }
    }

    var company: String {
        switch self {
        case .claude, .anthropic: "Anthropic"
        case .codex, .openai: "OpenAI"
        case .gemini: "Google"
        }
    }

    var executableName: String? {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .anthropic, .openai, .gemini: nil
        }
    }

    var websiteURL: URL {
        let address = switch self {
        case .claude: "https://claude.com/product/claude-code"
        case .codex: "https://developers.openai.com/codex/cli"
        case .anthropic: "https://platform.claude.com/keys/api-keys"
        case .openai: "https://platform.openai.com/api-keys"
        case .gemini: "https://aistudio.google.com/apikey"
        }
        return URL(string: address)!
    }

    // MARK: API keys

    var keychainAccount: String { self == .anthropic ? "anthropic-key" : "\(rawValue)-key" }

    var keyPlaceholder: String {
        switch self {
        case .anthropic: "sk-ant-…"
        case .openai: "sk-…"
        default: "AIza…"
        }
    }

    /// What's obviously wrong with a pasted key. The provider has the final say.
    func problem(withKey key: String) -> String? {
        let hasKeyShape = key.count >= 20 && !key.contains(where: \.isWhitespace)
        switch self {
        case .anthropic:
            if key.hasPrefix("sk-ant-admin") { return "That's an admin key. Create a normal API key instead." }
            return ClaudeAPI.looksLikeKey(key) ? nil : "That doesn't look like an Anthropic key. They start with sk-ant-"
        case .openai:
            if key.hasPrefix("sk-ant-") { return "That's an Anthropic key. Pick Anthropic above, or paste an OpenAI key." }
            return hasKeyShape && key.hasPrefix("sk-") ? nil : "That doesn't look like an OpenAI key. They start with sk-"
        default: return hasKeyShape ? nil : "That doesn't look like an API key."
        }
    }

    /// For the providers that speak OpenAI's chat API.
    var chatCompletionsURL: URL? {
        switch self {
        case .openai: URL(string: "https://api.openai.com/v1/chat/completions")
        case .gemini: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        default: nil
        }
    }

    // MARK: Models

    /// Offered before the provider has been asked for its own list. The first is the recommended one.
    var defaultModels: [ModelChoice] {
        switch self {
        case .claude, .anthropic: ModelCatalog.claude
        // A placeholder until the account's own list arrives.
        case .codex: [.init(id: "", name: "Codex default", note: "Recommended")]
        case .openai: ModelCatalog.openai
        case .gemini: ModelCatalog.gemini
        }
    }

    var modelID: String {
        get { UserDefaults.standard.string(forKey: "model.\(rawValue)") ?? defaultModels[0].id }
        nonmutating set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "model.\(rawValue)")
        }
    }

    // MARK: Command line tools

    /// Apps opened from Finder don't get the shell's PATH, so look where these tools install themselves.
    var executablePath: String? {
        guard let executableName else { return nil }
        let home = NSHomeDirectory()
        let installFolders = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin", "\(home)/.claude/local",
            "\(home)/.npm-global/bin",
        ]
        return installFolders.map { "\($0)/\(executableName)" }.first(where: FileManager.default.isExecutableFile)
    }

    /// For snapshots of the "not installed" state on a Mac that has everything.
    static var pretendMissing: Set<Connection> = []
    var isInstalled: Bool { usesAPIKey || (executablePath != nil && !Self.pretendMissing.contains(self)) }
}

/// Starting `claude` takes a second or more, so one process waits, already started, for the next
/// question. Each process answers once, which keeps pastes from remembering each other.
final class ModelClient {
    static let supportFolder = URL.applicationSupportDirectory.appending(
        // The local test build keeps its own files, so it never touches the real app's.
        path: Bundle.main.bundleIdentifier?.hasSuffix(".local") == true ? "Hunch Local" : "Hunch", directoryHint: .isDirectory)

    var connection: Connection { didSet { if connection != oldValue { warmUp() } } }
    private var warmProcess: ToolProcess?
    private let urlSession = URLSession(configuration: .ephemeral)

    init(connection: Connection) {
        self.connection = connection
        // A dead child process should fail a write, not end the app.
        signal(SIGPIPE, SIG_IGN)
        try? FileManager.default.createDirectory(at: Self.supportFolder, withIntermediateDirectories: true)
    }

    func warmUp() {
        warmProcess?.stop()
        warmProcess = connection == .claude ? try? startTool(claudeArguments) : nil
    }

    func stop() {
        warmProcess?.stop()
        warmProcess = nil
    }

    func ask(_ prompt: String, pictures: [Data] = []) async throws -> String {
        switch connection {
        case .claude: try await askClaude(prompt, pictures)
        case .codex: try await askCodex(prompt, pictures)
        case .anthropic, .openai, .gemini: try await askWithAPIKey(prompt, pictures)
        }
    }

    private func savedAPIKey() -> String? {
        guard let key = Keychain.read(connection.keychainAccount).map({ String(decoding: $0, as: UTF8.self) }),
              !key.isEmpty else { return nil }
        return key
    }

    // MARK: Claude Code

    private var claudeArguments: [String] {
        // No tools, MCP servers, settings or saved session: it can only look and answer.
        ["-p", "--model", connection.modelID, "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence",
         "--system-prompt", Guess.systemPrompt]
    }

    private func askClaude(_ prompt: String, _ pictures: [Data]) async throws -> String {
        let question = try ClaudeStream.question(prompt, jpegs: pictures)
        var process = try warmProcess.flatMap { $0.isRunning ? $0 : nil } ?? startTool(claudeArguments)
        warmProcess = nil
        defer { if warmProcess == nil { warmUp() } }
        do { try await process.send(question) } catch {
            // It died while waiting: one fresh try.
            process = try startTool(claudeArguments)
            try await process.send(question)
        }
        return try await process.firstAnswer(within: .seconds(20)) { line in
            guard let result = ClaudeStream.result(in: line) else { return nil }
            if result.failed { throw ConnectionError.fromToolOutput(result.text, toolName: Connection.claude.name) }
            return result.text
        }
    }

    // MARK: Which models

    /// Empty when the provider's list can't be had.
    func fetchModels() async -> [ModelChoice] {
        switch connection {
        case .claude:
            return []
        case .codex:
            guard let process = try? startTool(["debug", "models"]),
                  let json = try? await process.allOutput(within: .seconds(20)) else { return [] }
            return ModelList.codex(json)
        case .anthropic, .openai, .gemini:
            guard let key = savedAPIKey() else { return [] }
            let modelsURL = connection.chatCompletionsURL
                .map { $0.deletingLastPathComponent().deletingLastPathComponent().appending(path: "models") }
                ?? URL(string: "https://api.anthropic.com/v1/models?limit=100")!
            var request = URLRequest(url: modelsURL, timeoutInterval: 15)
            if connection == .anthropic {
                request.setValue(key, forHTTPHeaderField: "x-api-key")
                request.setValue(ClaudeAPI.version, forHTTPHeaderField: "anthropic-version")
            } else {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            guard let (data, response) = try? await urlSession.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
            return connection == .anthropic ? ModelList.anthropic(data) : ModelList.chat(data, gemini: connection == .gemini)
        }
    }

    // MARK: Codex

    private func askCodex(_ prompt: String, _ pictures: [Data]) async throws -> String {
        var arguments = ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "-c", "model_reasoning_effort=low"]
        if !connection.modelID.isEmpty { arguments += ["-m", connection.modelID] }
        let requestID = UUID().uuidString
        let pictureFiles = pictures.indices.map { Self.supportFolder.appending(path: "look-\(requestID)-\($0).jpg") }
        defer { for file in pictureFiles { try? FileManager.default.removeItem(at: file) } }
        for (file, jpeg) in zip(pictureFiles, pictures) {
            let created = FileManager.default.createFile(atPath: file.path, contents: jpeg, attributes: [.posixPermissions: 0o600])
            guard created else { throw ConnectionError.other("Couldn't hand the picture to Codex") }
            arguments += ["-i", file.path]
        }
        let process = try startTool(arguments + ["-"])
        try await process.send(Data("\(Guess.systemPrompt)\n\n\(prompt)".utf8))
        // Codex prints only its final message on stdout, so any line there is the answer.
        return try await process.firstAnswer(within: .seconds(30)) { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
    }

    private func startTool(_ arguments: [String]) throws -> ToolProcess {
        guard let path = connection.executablePath else { throw ConnectionError.toolNotInstalled(connection.name) }
        return try ToolProcess(path: path, arguments: arguments, folder: Self.supportFolder, toolName: connection.name)
    }

    // MARK: API key

    private func askWithAPIKey(_ prompt: String, _ pictures: [Data]) async throws -> String {
        guard let key = savedAPIKey() else { throw ConnectionError.noKey }
        let chatURL = connection.chatCompletionsURL
        let usesOpenAIFormat = chatURL != nil
        let model = connection.modelID
        var request = URLRequest(url: chatURL ?? ClaudeAPI.url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if usesOpenAIFormat {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.httpBody = try OpenAIAPI.body(model: model, system: Guess.systemPrompt, text: prompt, jpegs: pictures)
        } else {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(ClaudeAPI.version, forHTTPHeaderField: "anthropic-version")
            request.httpBody = try ClaudeAPI.body(model: model, system: Guess.systemPrompt, text: prompt, jpegs: pictures)
        }
        for attempt in 0..<2 {
            do {
                let (data, response) = try await urlSession.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 { return try usesOpenAIFormat ? OpenAIAPI.text(from: data) : ClaudeAPI.text(from: data) }
                let error = usesOpenAIFormat
                    ? OpenAIAPI.error(status: status, body: data)
                    : ClaudeAPI.error(status: status, body: data)
                guard error == .busy, attempt == 0 else { throw error }
                // Busy servers usually clear: one more go.
                try await Task.sleep(for: .milliseconds(600))
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw error.code == .timedOut ? ConnectionError.timedOut : ConnectionError.offline
            }
        }
        throw ConnectionError.busy
    }
}

private final class ToolProcess {
    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    private let toolName: String

    init(path: String, arguments: [String], folder: URL, toolName: String) throws {
        self.toolName = toolName
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        let toolFolder = URL(filePath: path).deletingLastPathComponent().path
        environment["PATH"] = "\(toolFolder):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { throw ConnectionError.toolNotInstalled(toolName) }
    }

    var isRunning: Bool { process.isRunning }
    func stop() { if process.isRunning { process.terminate() } }

    func send(_ data: Data) async throws { try await Self.write(data, to: input.fileHandleForWriting) }

    /// A picture is bigger than the pipe, so this blocks until the tool reads it: keep it off the main thread.
    @concurrent private static func write(_ data: Data, to handle: FileHandle) async throws {
        try handle.write(contentsOf: data)
        try handle.close()
    }

    func allOutput(within timeLimit: Duration) async throws -> Data {
        try? input.fileHandleForWriting.close()
        let timeout = Task {
            try await Task.sleep(for: timeLimit)
            stop()
        }
        defer { timeout.cancel(); stop() }
        var text = ""
        for try await line in output.fileHandleForReading.bytes.lines { text += line + "\n" }
        return Data(text.utf8)
    }

    /// Stops the tool when an answer is found, the task is cancelled, or time runs out.
    func firstAnswer(within timeLimit: Duration, _ answer: (_ line: String) throws -> String?) async throws -> String {
        var ranOutOfTime = false
        let timeout = Task {
            try await Task.sleep(for: timeLimit)
            ranOutOfTime = true
            stop()
        }
        defer { timeout.cancel(); stop() }
        return try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                if let found = try answer(line) { return found }
            }
            try Task.checkCancellation()
            if ranOutOfTime { throw ConnectionError.timedOut }
            let errorOutput = String(decoding: (try? errors.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
            throw ConnectionError.fromToolOutput(errorOutput, toolName: toolName)
        } onCancel: { [process] in process.terminate() }
    }
}
