import Carbon.HIToolbox
import AppKit
import HunchCore
import Observation
import ServiceManagement

/// What the pill shows.
enum Pill: Equatable {
    case looking
    case pasted(String, others: [Clip])
    case pick([Clip])
    case note(String, symbol: String)
    /// A permission is missing: say which, and offer to grant it.
    case allow(Permission)
    /// The model connection needs the person's attention: say what, and offer Settings.
    case fix(String)

    /// How long it stays by itself.
    var stay: Duration? {
        switch self {
        case .looking: nil
        case .pasted(_, let others): others.isEmpty ? .seconds(1.4) : .seconds(2.6)
        case .pick: .seconds(10)
        case .allow, .fix: .seconds(8)
        case .note: .seconds(2.6)
        }
    }
}


/// Whether the chosen connection is known to work.
enum Status: Equatable {
    case unknown, checking, ok
    case failed(Trouble)
}

/// The app's state, and everything that can happen to it.
@Observable final class Hunch {
    private(set) var history = History()
    private(set) var pill: Pill?
    private(set) var anchor = CGPoint.zero
    /// True when the last guess was made without a picture of the screen.
    private(set) var blind = false
    /// True when the list is showing because Hunch couldn't decide, not because the user asked for the others.
    private(set) var unsure = false
    /// The model found nothing that fits, so the list shows the latest copies instead.
    private(set) var stumped = false
    /// The highlighted row while picking.
    private(set) var selected = 0
    private(set) var canPaste = false
    private(set) var canLook = false
    /// What setup's own fields are called, since Hunch can't ask itself through Accessibility.
    @ObservationIgnored var hint: String?

    var shortcut: Shortcut { didSet { defaults.set(shortcut, for: "textShortcut") } }
    /// The second key: the same guess, among copied images.
    var imageShortcut: Shortcut { didSet { defaults.set(imageShortcut, for: "imageShortcut") } }
    /// The user's own patterns for copies that must never be sent.
    private(set) var patterns: [String] { didSet { defaults.set(patterns, forKey: "patterns"); Secrets.use(patterns) } }

    /// Nil when the pattern was added; otherwise what is wrong with it.
    func addPattern(_ pattern: String) -> String? {
        if let problem = Secrets.problem(with: pattern) { return problem }
        if patterns.contains(pattern) { return "You already have that one" }
        patterns.append(pattern)
        return nil
    }

    func removePattern(_ pattern: String) { patterns.removeAll { $0 == pattern } }

    /// True while Settings is listening for a new shortcut, so the current ones don't fire.
    var recording = false
    /// Shortcuts macOS wouldn't give us, because something else holds them.
    var taken: (text: Bool, image: Bool) = (false, false)
    /// The model the chosen connection uses.
    private(set) var modelName = ""
    /// The models the chosen connection offers, recommended first. Asked from the provider, so nobody types a name.
    private(set) var models: [Connection.Choice] = []
    @ObservationIgnored private var listing: Task<Void, Never>?

    /// Called once at launch, and whenever the connection changes.
    func offerModels() {
        let saved = defaults.data(forKey: "models.\(connection.rawValue)").flatMap { try? JSONDecoder().decode([Connection.Choice].self, from: $0) }
        models = saved ?? connection.models
        // "Sonnet" used to be all Hunch said. Now it names the version, so move an old choice across.
        if let named = ModelCatalog.current(for: connection.modelName) { connection.modelName = named }
        modelName = connection.modelName
        listing?.cancel()
        listing = Task { [connection] in
            let fresh = await brain.models()
            guard !Task.isCancelled, connection == self.connection, !fresh.isEmpty else { return }
            models = fresh
            defaults.set(try? JSONEncoder().encode(fresh), forKey: "models.\(connection.rawValue)")
            // The saved choice is gone, or was never one this account could use: take the recommended one.
            if !fresh.contains(where: { $0.id == modelName }) { useModel(fresh[0].id) }
        }
    }
    private(set) var connection: Connection { didSet { defaults.set(connection.rawValue, forKey: "connection"); brain.connection = connection } }
    private(set) var link = Status.unknown {
        didSet {
            // Remember a working connection, so launching doesn't have to spend a question to find out.
            if link == .ok { defaults.set(connection.rawValue, forKey: "linked") }
            if case .failed(let trouble) = link, trouble.needsSetup { defaults.removeObject(forKey: "linked") }
        }
    }
    var connected: Bool { link == .ok }
    /// The bubble sits above the text cursor when there is no room under it.
    var above = false
    var hasKey: Bool { access(keyPath: \.link); return Keychain.read(connection.keyName) != nil }
    var ready: Bool { canPaste && canLook }

    @ObservationIgnored private let desk: any Desk
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let brain: Brain
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var checking: Task<Void, Never>?

    init(desk: any Desk, defaults: UserDefaults = .standard) {
        self.desk = desk
        self.defaults = defaults
        let old = Shortcut(old: defaults.string(forKey: "shortcut"))
        shortcut = defaults.shortcut("textShortcut") ?? old ?? .text
        imageShortcut = defaults.shortcut("imageShortcut") ?? old.map { Shortcut(key: $0.key, modifiers: $0.modifiers | ($0.modifiers & shiftKey == 0 ? shiftKey : optionKey), label: $0.label) } ?? .image
        let patterns = defaults.stringArray(forKey: "patterns") ?? []
        self.patterns = patterns
        Secrets.use(patterns)
        // Start with whatever is already on this Mac; the key is the fallback anyone can use.
        let connection = defaults.string(forKey: "connection").flatMap(Connection.init)
            ?? (defaults.string(forKey: "model") == "codex" ? .codex : Connection.apps.first(where: \.isInstalled) ?? .key)
        self.connection = connection
        brain = Brain(connection: connection)
        let stillThere = connection.isKey ? Keychain.read(connection.keyName) != nil : connection.isInstalled
        if defaults.string(forKey: "linked") == connection.rawValue, stillThere { link = .ok }
        history = History(Vault.load())
        checkLock()
        (models, modelName) = (connection.models, connection.modelName)
        checkPermissions()
    }

    func checkPermissions() {
        if desk.canPaste != canPaste { canPaste = desk.canPaste }
        if desk.canLook != canLook { canLook = desk.canLook }
    }

    func watchClipboard() {
        guard let clip = desk.newClip() else { return }
        history.add(clip)
        save()
    }

    /// True when macOS wants a password before Hunch may read what it saved in the Keychain.
    private(set) var locked = false
    @ObservationIgnored var pretendLocked = false

    func checkLock() {
        let now = pretendLocked || Keychain.isLocked("history") || (connection.isKey && Keychain.isLocked(connection.keyName))
        if now != locked { locked = now }
    }

    /// The person has been told what's coming: let macOS ask, then pick up what was saved.
    func unlock() {
        Keychain.adopt("history")
        if connection.isKey { Keychain.adopt(connection.keyName) }
        // macOS's password prompt leaves whichever app was behind it in front. Come back, now and once it has gone.
        holdFront()
        pretendLocked = false
        checkLock()
        guard !locked else { return }
        var merged = History(Vault.load())
        for clip in history.clips.reversed() { merged.add(clip) }
        history = merged
        save()
        if !connected { verify() }
    }

    /// Copies survive a restart: the text ones are kept in an encrypted file.
    private func save() {
        guard !locked else { return }
        Vault.save(history.savable(since: .distantPast))
    }

    func forget() {
        history.forget()
        Vault.erase()
        if asking == nil { hide() }
    }

    // MARK: Connecting

    func use(_ next: Connection) {
        guard next != connection || !connected else { return }
        connection = next
        checkLock()
        offerModels()
        verify()
    }

    func useModel(_ name: String) {
        connection.modelName = name
        modelName = connection.modelName
        brain.warm()
        verify()
    }

    /// Asks the model one tiny question, to find out for real whether the connection works.
    func verify() {
        checking?.cancel()
        if connection.isKey, Keychain.read(connection.keyName) == nil { return link = .failed(.noKey) }
        if !connection.isInstalled { return link = .failed(.missing(connection.name)) }
        link = .checking
        checking = Task {
            do {
                _ = try await brain.ask("This is a connection test. Reply with {\"picks\":[],\"sure\":0,\"why\":\"ok\"}")
                if !Task.isCancelled { link = .ok }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { link = .failed(error as? Trouble ?? .other("Something went wrong, try again")) }
            }
        }
    }

    /// Saves a pasted key for the chosen connection and tries it. Returns what's wrong with it, if that's obvious without asking.
    func connect(key pasted: String) -> String? {
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        if let complaint = connection.complaint(about: key) { return complaint }
        guard Keychain.write(Data(key.utf8), to: connection.keyName) else { return "Couldn't save the key to your Keychain." }
        offerModels()
        verify()
        return nil
    }

    func removeKey() {
        checking?.cancel()
        Keychain.delete(connection.keyName)
        if connection.isKey { link = .failed(.noKey) }
    }

    // MARK: The key

    /// `images` is the second key: the same guess, among copied images.
    func summon(images: Bool = false) {
        if case .pasted(_, let others) = pill, !others.isEmpty {
            (unsure, stumped) = (false, false)
            return show(.pick(others))
        }  // pressed again: wrong guess
        guard asking == nil else { return }
        watchClipboard()
        checkPermissions()
        // Without these the guess would be blind or couldn't paste, so ask right here instead of failing quietly.
        if let missing: Permission = !canPaste ? .accessibility : !canLook ? .screen : nil {
            anchor = desk.place().anchor
            return show(.allow(missing))
        }
        // Hold on to the clips themselves, so a copy made while the model thinks can't shift the picks.
        let clips = Array(history.clips.filter { $0.isImage == images }.prefix(images ? Guess.sentImages : Guess.sent))
        var place = desk.place()
        if place.pid == getpid(), let hint { place.focus = hint }
        anchor = place.anchor
        guard !clips.isEmpty else { return show(.note(images ? "No images copied yet" : "Nothing copied yet", symbol: images ? "photo" : "doc.on.clipboard")) }
        show(.looking)
        round += 1
        asking = Task { [round] in
            let next = await answer(clips, at: place, images: images)
            // A cancelled round may finish late; it must not touch the one that replaced it.
            guard round == self.round else { return }
            asking = nil
            if let next { show(next) }
        }
    }

    private func answer(_ all: [Clip], at place: Place, images: Bool) async -> Pill? {
        do {
            let picture = await desk.picture(of: place)
            try Task.checkCancellation()
            blind = picture == nil
            stumped = false
            var clips = all
            var pictures = picture.map { [$0] } ?? []
            let prompt: String
            if images {
                let small = await Thumbnail.jpegs(of: all)
                clips = small.map(\.clip)
                pictures += small.map(\.jpeg)
                guard !clips.isEmpty else { return .note("Couldn't read those images", symbol: "photo") }
                prompt = Guess.imagePrompt(clips: clips, app: place.app, focus: place.focus, hasPicture: picture != nil)
            } else {
                prompt = Guess.prompt(clips: clips, app: place.app, focus: place.focus, hasPicture: picture != nil)
            }
            try Task.checkCancellation()
            let reply = try await brain.ask(prompt, pictures: pictures)
            try Task.checkCancellation()
            Journal.note(images: images, picture: picture, focus: place.focus, app: place.app, clips: clips.count, reply: reply)
            if !connected { link = .ok }
            guard let answer = Guess.parse(reply, count: clips.count) else { return .note("Got a muddled answer, try again", symbol: "questionmark") }
            switch Guess.decide(answer, clips: clips, sameApp: desk.frontPID == place.pid) {
            case .paste(let clip, let others): return put(clip, others: others)
            case .choose(let picks):
                unsure = true
                return .pick(picks)
            case .nothing:
                // Still let them pick: the model can be wrong, and a dead end helps nobody.
                (unsure, stumped) = (true, true)
                return .pick(Array(clips.prefix(3)))
            }
        } catch is CancellationError {
            return nil
        } catch let trouble as Trouble {
            if trouble.needsSetup {
                link = .failed(trouble)
                // The account's models may have changed under us: fetch the list again, which also moves off a dead one.
                if case .badModel = trouble { offerModels() }
                return .fix(trouble.message)
            }
            return .note(trouble.message, symbol: trouble == .offline ? "wifi.slash" : "exclamationmark.triangle")
        } catch {
            return .note("Something went wrong, try again", symbol: "exclamationmark.triangle")
        }
    }

    func select(_ index: Int) {
        guard case .pick(let clips) = pill, clips.indices.contains(index), index != selected else { return }
        selected = index
    }

    func move(_ by: Int) {
        guard case .pick(let clips) = pill else { return }
        selected = (selected + by + clips.count) % clips.count
    }

    /// Set by the app: opens Settings.
    @ObservationIgnored var openSettings: () -> Void = {}
    /// Keeps Hunch's window on top while a system prompt comes and goes.
    @ObservationIgnored var holdFront: () -> Void = {}

    /// Return or a click on the "fix" bubble.
    func fix() {
        hide()
        openSettings()
    }

    /// Return or a click on the permission bubble.
    func grant() {
        guard case .allow(let permission) = pill else { return }
        hide()
        permission.request()
    }

    func choose(_ index: Int) {
        guard case .pick(let clips) = pill, clips.indices.contains(index) else { return }
        show(put(clips[index], others: []))
    }

    /// Without permission to press ⌘V, the clip is left on the clipboard instead.
    private func put(_ clip: Clip, others: [Clip]) -> Pill {
        desk.put(clip, press: desk.canPaste)
        return desk.canPaste ? .pasted(clip.title, others: others) : .note("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard")
    }

    /// Copying from Hunch's own lists counts as a copy: it moves to the top like any other.
    func copy(_ clip: Clip) {
        desk.put(clip, press: false)
        history.add(clip)
        save()
    }

    func dismiss() {
        asking?.cancel()
        // Free the key at once, even if the cancelled request takes a moment to wind down.
        asking = nil
        round += 1
        hide()
    }

    private func show(_ next: Pill) {
        hiding?.cancel()
        selected = 0
        pill = next
        guard let stay = next.stay else { return }
        hiding = Task {
            try? await Task.sleep(for: stay)
            if !Task.isCancelled { pill = nil }
        }
    }

    private func hide() { hiding?.cancel(); pill = nil }

    /// For snapshots only: sets a scene without the outside world.
    func stage(_ clips: [Clip], _ pill: Pill?, connection: Connection = .claude, link: Status = .ok, unsure: Bool = true, blind: Bool = false, stumped: Bool = false) {
        self.stumped = stumped
        self.unsure = unsure
        self.blind = blind
        history = History(clips)
        self.pill = pill
        self.connection = connection
        (models, modelName) = (connection.models, connection.models[0].id)
        self.link = link
    }

    // MARK: Login

    var startsAtLogin: Bool {
        get { access(keyPath: \.startsAtLogin); return SMAppService.mainApp.status == .enabled }
        set {
            withMutation(keyPath: \.startsAtLogin) {
                do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { NSSound.beep() }
            }
        }
    }
}
