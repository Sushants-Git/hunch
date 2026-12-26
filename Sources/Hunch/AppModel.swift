import Carbon.HIToolbox
import AppKit
import HunchCore
import Observation
import ServiceManagement

enum Pill: Equatable {
    case looking
    case pasted(String, others: [Clip])
    case pick([Clip])
    case note(String, symbol: String)
    case needsPermission(Permission)
    case needsSetup(String)

    /// Nil means it stays until something replaces it.
    var displayDuration: Duration? {
        switch self {
        case .looking: nil
        case .pasted(_, let others): others.isEmpty ? .seconds(1.4) : .seconds(2.6)
        case .pick: .seconds(10)
        case .needsPermission, .needsSetup: .seconds(8)
        case .note: .seconds(2.6)
        }
    }
}

enum ConnectionStatus: Equatable {
    case unknown, checking, ok
    case failed(ConnectionError)
}

@Observable final class AppModel {
    private(set) var history = History()
    private(set) var pill: Pill?
    private(set) var pillAnchor = CGPoint.zero
    var showsPillAbove = false
    private(set) var hadNoScreenshot = false
    /// True when the list is showing because the model couldn't decide, not because the user asked for the others.
    private(set) var modelWasUnsure = false
    private(set) var modelFoundNoFit = false
    private(set) var selectedIndex = 0
    private(set) var canPaste = false
    private(set) var canCaptureScreen = false
    var hasPermissions: Bool { canPaste && canCaptureScreen }
    /// What setup's own fields are called, since Hunch can't ask itself through Accessibility.
    @ObservationIgnored var focusedFieldHint: String?

    var textShortcut: Shortcut { didSet { defaults.set(textShortcut, for: "textShortcut") } }
    var imageShortcut: Shortcut { didSet { defaults.set(imageShortcut, for: "imageShortcut") } }
    /// True while a view is listening for key presses itself, so the shortcuts don't fire.
    var isRecordingShortcut = false
    var unavailableShortcuts: (text: Bool, image: Bool) = (false, false)

    /// The user's own patterns for copies that must never be sent.
    private(set) var patterns: [String] {
        didSet {
            defaults.set(patterns, forKey: "patterns")
            Secrets.useCustomPatterns(patterns)
        }
    }

    private(set) var connection: Connection {
        didSet {
            defaults.set(connection.rawValue, forKey: "connection")
            modelClient.connection = connection
        }
    }
    private(set) var connectionStatus = ConnectionStatus.unknown {
        didSet {
            // Remember a working connection, so launching doesn't have to spend a question to find out.
            if connectionStatus == .ok { defaults.set(connection.rawValue, forKey: "linked") }
            if case .failed(let error) = connectionStatus, error.needsSetup { defaults.removeObject(forKey: "linked") }
        }
    }
    var isConnected: Bool { connectionStatus == .ok }
    var hasAPIKey: Bool {
        // The Keychain isn't observable. Reading the status makes views look again when the key changes.
        access(keyPath: \.connectionStatus)
        return Keychain.read(connection.keychainAccount) != nil
    }

    private(set) var modelID = ""
    private(set) var availableModels: [ModelChoice] = []

    /// True when macOS wants a password before Hunch may read what it saved in the Keychain.
    private(set) var isLocked = false
    @ObservationIgnored var pretendLocked = false

    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var keepWindowsInFront: () -> Void = {}

    @ObservationIgnored let modelClient: ModelClient
    @ObservationIgnored private let system: any SystemAccess
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var guessTask: Task<Void, Never>?
    /// Counts guesses, so a cancelled one that finishes late can tell it has been replaced.
    @ObservationIgnored private var guessRound = 0
    @ObservationIgnored private var hidePillTask: Task<Void, Never>?
    @ObservationIgnored private var verifyTask: Task<Void, Never>?
    @ObservationIgnored private var modelListTask: Task<Void, Never>?

    init(system: any SystemAccess, defaults: UserDefaults = .standard) {
        self.system = system
        self.defaults = defaults
        let legacyShortcut = Shortcut(legacyName: defaults.string(forKey: "shortcut"))
        // Someone with an old single shortcut gets an image one beside it: Shift added, or Option if Shift is taken.
        let legacyImageShortcut = legacyShortcut.map { text in
            let extraModifier = text.modifiers & shiftKey == 0 ? shiftKey : optionKey
            return Shortcut(key: text.key, modifiers: text.modifiers | extraModifier, label: text.label)
        }
        textShortcut = defaults.shortcut("textShortcut") ?? legacyShortcut ?? .text
        imageShortcut = defaults.shortcut("imageShortcut") ?? legacyImageShortcut ?? .image
        let patterns = defaults.stringArray(forKey: "patterns") ?? []
        self.patterns = patterns
        Secrets.useCustomPatterns(patterns)
        // Start with whatever is already on this Mac; the API key is the fallback anyone can use.
        let connection = defaults.string(forKey: "connection").flatMap(Connection.init)
            ?? (defaults.string(forKey: "model") == "codex" ? .codex : Connection.apps.first(where: \.isInstalled) ?? .anthropic)
        self.connection = connection
        modelClient = ModelClient(connection: connection)
        let isStillAvailable = connection.usesAPIKey ? Keychain.read(connection.keychainAccount) != nil : connection.isInstalled
        if defaults.string(forKey: "linked") == connection.rawValue, isStillAvailable { connectionStatus = .ok }
        history = History(HistoryStore.load())
        checkLock()
        availableModels = connection.defaultModels
        modelID = connection.modelID
        checkPermissions()
    }

    func checkPermissions() {
        if system.canPaste != canPaste { canPaste = system.canPaste }
        if system.canCaptureScreen != canCaptureScreen { canCaptureScreen = system.canCaptureScreen }
    }

    // MARK: History

    func recordNewClip() {
        guard let clip = system.newClip() else { return }
        history.add(clip)
        saveHistory()
    }

    /// Copying from Hunch's own lists counts as a copy: it moves to the top like any other.
    func copy(_ clip: Clip) {
        system.copyToClipboard(clip, thenPaste: false)
        history.add(clip)
        saveHistory()
    }

    func forgetHistory() {
        history.forget()
        HistoryStore.erase()
        if guessTask == nil { hidePill() }
    }

    private func saveHistory() {
        guard !isLocked else { return }
        HistoryStore.save(history.savableClips(since: .distantPast))
    }

    func checkLock() {
        let isLockedNow = pretendLocked || Keychain.isLocked("history")
            || (connection.usesAPIKey && Keychain.isLocked(connection.keychainAccount))
        if isLockedNow != isLocked { isLocked = isLockedNow }
    }

    /// The person has been told what's coming: let macOS ask, then pick up what was saved.
    func unlock() {
        Keychain.adopt("history")
        if connection.usesAPIKey { Keychain.adopt(connection.keychainAccount) }
        // macOS's password prompt leaves whichever app was behind it in front.
        keepWindowsInFront()
        pretendLocked = false
        checkLock()
        guard !isLocked else { return }
        var merged = History(HistoryStore.load())
        for clip in history.clips.reversed() { merged.add(clip) }
        history = merged
        saveHistory()
        if !isConnected { verifyConnection() }
    }

    // MARK: Secret patterns

    /// Nil when the pattern was added; otherwise what is wrong with it.
    func addPattern(_ pattern: String) -> String? {
        if let problem = Secrets.problem(with: pattern) { return problem }
        if patterns.contains(pattern) { return "You already have that one" }
        patterns.append(pattern)
        return nil
    }

    func removePattern(_ pattern: String) { patterns.removeAll { $0 == pattern } }

    // MARK: Connecting

    func useConnection(_ newConnection: Connection) {
        guard newConnection != connection || !isConnected else { return }
        connection = newConnection
        checkLock()
        refreshModels()
        verifyConnection()
    }

    func useModel(_ id: String) {
        connection.modelID = id
        modelID = connection.modelID
        modelClient.warmUp()
        verifyConnection()
    }

    /// Shows the saved or built-in model list at once, then asks the provider for its own.
    func refreshModels() {
        let savedModels = defaults.data(forKey: "models.\(connection.rawValue)")
            .flatMap { try? JSONDecoder().decode([ModelChoice].self, from: $0) }
        availableModels = savedModels ?? connection.defaultModels
        // Older builds saved a short name like "sonnet". Move it across to the exact version.
        if let currentID = ModelCatalog.currentID(forLegacyName: connection.modelID) { connection.modelID = currentID }
        modelID = connection.modelID
        modelListTask?.cancel()
        modelListTask = Task { [connection] in
            let fetchedModels = await modelClient.fetchModels()
            guard !Task.isCancelled, connection == self.connection, !fetchedModels.isEmpty else { return }
            availableModels = fetchedModels
            defaults.set(try? JSONEncoder().encode(fetchedModels), forKey: "models.\(connection.rawValue)")
            // The saved choice is gone, or was never one this account could use: take the recommended one.
            if !fetchedModels.contains(where: { $0.id == modelID }) { useModel(fetchedModels[0].id) }
        }
    }

    /// Asks the model one tiny question, to find out for real whether the connection works.
    func verifyConnection() {
        verifyTask?.cancel()
        if connection.usesAPIKey, Keychain.read(connection.keychainAccount) == nil {
            connectionStatus = .failed(.noKey)
            return
        }
        if !connection.isInstalled {
            connectionStatus = .failed(.toolNotInstalled(connection.name))
            return
        }
        connectionStatus = .checking
        verifyTask = Task {
            do {
                _ = try await modelClient.ask("This is a connection test. Reply with {\"picks\":[],\"sure\":0,\"why\":\"ok\"}")
                if !Task.isCancelled { connectionStatus = .ok }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                connectionStatus = .failed(error as? ConnectionError ?? .other("Something went wrong, try again"))
            }
        }
    }

    /// Returns what's wrong with the key, if that's obvious without asking the provider.
    func connect(key pastedKey: String) -> String? {
        let key = pastedKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = connection.problem(withKey: key) { return problem }
        guard Keychain.write(Data(key.utf8), to: connection.keychainAccount) else {
            return "Couldn't save the key to your Keychain."
        }
        refreshModels()
        verifyConnection()
        return nil
    }

    func removeKey() {
        verifyTask?.cancel()
        Keychain.delete(connection.keychainAccount)
        if connection.usesAPIKey { connectionStatus = .failed(.noKey) }
    }

    // MARK: Guessing

    func startGuess(images: Bool = false) {
        // Pressed again right after a paste: that guess was wrong, so offer the others.
        if case .pasted(_, let others) = pill, !others.isEmpty {
            modelWasUnsure = false
            modelFoundNoFit = false
            showPill(.pick(others))
            return
        }
        guard guessTask == nil else { return }
        recordNewClip()
        checkPermissions()
        // Without these the guess would have no screenshot or couldn't paste, so ask right here instead of failing quietly.
        if let missingPermission: Permission = !canPaste ? .accessibility : !canCaptureScreen ? .screen : nil {
            pillAnchor = system.currentPasteTarget().pillAnchor
            showPill(.needsPermission(missingPermission))
            return
        }
        // Hold on to the clips themselves, so a copy made while the model thinks can't shift the picks.
        let candidates = Array(
            history.clips.filter { $0.isImage == images }.prefix(images ? Guess.maxImageClips : Guess.maxTextClips))
        var target = system.currentPasteTarget()
        if target.processID == getpid(), let focusedFieldHint { target.fieldDescription = focusedFieldHint }
        pillAnchor = target.pillAnchor
        guard !candidates.isEmpty else {
            showPill(.note(images ? "No images copied yet" : "Nothing copied yet", symbol: images ? "photo" : "doc.on.clipboard"))
            return
        }
        showPill(.looking)
        guessRound += 1
        guessTask = Task { [guessRound] in
            let result = await guess(among: candidates, for: target, images: images)
            // A cancelled round may finish late; it must not touch the one that replaced it.
            guard guessRound == self.guessRound else { return }
            guessTask = nil
            if let result { showPill(result) }
        }
    }

    /// Returns what the pill should show next, or nil if the guess was cancelled.
    private func guess(among candidates: [Clip], for target: PasteTarget, images: Bool) async -> Pill? {
        do {
            let screenshot = await system.screenshot(of: target)
            try Task.checkCancellation()
            hadNoScreenshot = screenshot == nil
            modelFoundNoFit = false
            var clips = candidates
            var pictures = screenshot.map { [$0] } ?? []
            let prompt: String
            if images {
                let thumbnails = await Thumbnail.jpegs(of: candidates)
                clips = thumbnails.map(\.clip)
                pictures += thumbnails.map(\.jpeg)
                guard !clips.isEmpty else { return .note("Couldn't read those images", symbol: "photo") }
                prompt = Guess.imagePrompt(
                    clips: clips, app: target.appName, focus: target.fieldDescription, hasPicture: screenshot != nil)
            } else {
                prompt = Guess.prompt(
                    clips: clips, app: target.appName, focus: target.fieldDescription, hasPicture: screenshot != nil)
            }
            try Task.checkCancellation()
            let reply = try await modelClient.ask(prompt, pictures: pictures)
            try Task.checkCancellation()
            GuessLog.record(
                images: images, screenshot: screenshot, fieldDescription: target.fieldDescription, app: target.appName,
                clipCount: clips.count, reply: reply)
            if !isConnected { connectionStatus = .ok }
            guard let answer = Guess.parse(reply, clipCount: clips.count) else {
                return .note("Got a muddled answer, try again", symbol: "questionmark")
            }
            switch Guess.decide(answer, clips: clips, sameApp: system.frontProcessID == target.processID) {
            case .paste(let clip, let others):
                return paste(clip, others: others)
            case .choose(let picks):
                modelWasUnsure = true
                return .pick(picks)
            case .nothing:
                // Still let them pick: the model can be wrong, and a dead end helps nobody.
                modelWasUnsure = true
                modelFoundNoFit = true
                return .pick(Array(clips.prefix(3)))
            }
        } catch is CancellationError {
            return nil
        } catch let error as ConnectionError {
            if error.needsSetup {
                connectionStatus = .failed(error)
                // The account's models may have changed: fetch the list again, which also moves off a dead one.
                if case .modelUnavailable = error { refreshModels() }
                return .needsSetup(error.message)
            }
            return .note(error.message, symbol: error == .offline ? "wifi.slash" : "exclamationmark.triangle")
        } catch {
            return .note("Something went wrong, try again", symbol: "exclamationmark.triangle")
        }
    }

    /// Without permission to press ⌘V, the clip is left on the clipboard instead.
    private func paste(_ clip: Clip, others: [Clip]) -> Pill {
        system.copyToClipboard(clip, thenPaste: system.canPaste)
        return system.canPaste
            ? .pasted(clip.title, others: others)
            : .note("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard")
    }

    // MARK: The pill

    func select(_ index: Int) {
        guard case .pick(let clips) = pill, clips.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
    }

    func moveSelection(by offset: Int) {
        guard case .pick(let clips) = pill else { return }
        selectedIndex = (selectedIndex + offset + clips.count) % clips.count
    }

    func choose(_ index: Int) {
        guard case .pick(let clips) = pill, clips.indices.contains(index) else { return }
        showPill(paste(clips[index], others: []))
    }

    func openSettingsFromPill() {
        hidePill()
        openSettings()
    }

    func grantMissingPermission() {
        guard case .needsPermission(let permission) = pill else { return }
        hidePill()
        permission.request()
    }

    func dismiss() {
        guessTask?.cancel()
        // Free the shortcut at once, even if the cancelled request takes a moment to wind down.
        guessTask = nil
        guessRound += 1
        hidePill()
    }

    private func showPill(_ newPill: Pill) {
        hidePillTask?.cancel()
        selectedIndex = 0
        pill = newPill
        guard let displayDuration = newPill.displayDuration else { return }
        hidePillTask = Task {
            try? await Task.sleep(for: displayDuration)
            if !Task.isCancelled { pill = nil }
        }
    }

    private func hidePill() {
        hidePillTask?.cancel()
        pill = nil
    }

    /// For snapshots only: sets a scene without touching the real system.
    func stageForSnapshot(
        clips: [Clip], pill: Pill?, connection: Connection = .claude, connectionStatus: ConnectionStatus = .ok,
        modelWasUnsure: Bool = true, hadNoScreenshot: Bool = false, modelFoundNoFit: Bool = false
    ) {
        self.modelFoundNoFit = modelFoundNoFit
        self.modelWasUnsure = modelWasUnsure
        self.hadNoScreenshot = hadNoScreenshot
        history = History(clips)
        self.pill = pill
        self.connection = connection
        availableModels = connection.defaultModels
        modelID = connection.defaultModels[0].id
        self.connectionStatus = connectionStatus
    }

    // MARK: Login

    var startsAtLogin: Bool {
        get {
            access(keyPath: \.startsAtLogin)
            return SMAppService.mainApp.status == .enabled
        }
        set {
            withMutation(keyPath: \.startsAtLogin) {
                do {
                    try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                } catch {
                    NSSound.beep()
                }
            }
        }
    }
}
