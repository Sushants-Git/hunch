import Carbon.HIToolbox
import HunchCore
import SwiftUI

struct SettingsView: View {
    @Bindable var app: Hunch
    @State var draft = ""
    @State var complaint: String?

    /// Whether the list under Never sent is showing. It starts closed, as one line.
    @State private var showsHidden = false

    /// How tall everything is, so the window can be exactly that tall, or scroll on a small screen.
    @State private var tall: CGFloat = 640

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 460, height: min(tall, (NSScreen.main?.visibleFrame.height ?? 800) - 60))
        .background(Color.paper)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 22) {
            if app.locked { card { LockedView(app: app) } }
            section("Model") {
                ConnectView(app: app, compact: true)
                card { row("Model") { models } }
            }
            section("Shortcuts") {
                card {
                    row("Paste the right text") { ShortcutRecorder(app: app, image: false) }
                    divider
                    row("Paste the right image") { ShortcutRecorder(app: app, image: true) }
                }
            }
            section("Never sent") {
                card {
                    Button { showsHidden.toggle() } label: {
                        row("Keys, passwords and secrets", height: 40) {
                            if !app.patterns.isEmpty {
                                Text("+ \(app.patterns.count) of yours").font(.system(size: 11)).foregroundStyle(Color.quiet)
                            }
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.quiet)
                                .rotationEffect(.degrees(showsHidden ? 90 : 0))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsHidden ? "Hide what is never sent" : "Show what is never sent")
                    if showsHidden { hidden }
                }
                Text(showsHidden
                    ? "Copies like these stay on your Mac. The model is only told that something is hidden. Add a pattern (a regular expression) for anything else you never want sent, such as an order number or an internal ID."
                    : "Copies like these stay on your Mac. Open this to see them or add your own.")
                    .font(.system(size: 11)).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            section("General") {
                card { row("Start at login") { Toggle("Start at login", isOn: $app.startsAtLogin).labelsHidden().toggleStyle(.switch).controlSize(.small) } }
            }
            Text("Each press sends a picture of the front window and your recent copies to \(app.connection.company), so it can pick one. Copies under Never sent are left out, and copies from password managers are never recorded. Your copies are saved on this Mac, encrypted.")
                .font(.system(size: 11)).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 24)
        .frame(width: 460)
    }

    private var listed: Connection.Choice? { app.models.first { $0.id == app.modelName } }

    /// The models this connection offers, the recommended one first.
    private var models: some View {
        Menu {
            ForEach(app.models) { model in
                Button { app.useModel(model.id) } label: {
                    Text(model.name)
                    if !model.note.isEmpty { Text(model.note) }
                    if model.id == app.modelName { Image(systemName: "checkmark") }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(listed?.name ?? app.modelName).foregroundStyle(Color.ink).lineLimit(1)
                if let note = listed?.note, !note.isEmpty {
                    Text(note).font(.system(size: 10, weight: .semibold)).foregroundStyle(note == "Recommended" ? Color.good : Color.quiet)
                        .padding(.horizontal, 6).frame(height: 16)
                        .background((note == "Recommended" ? Color.good : Color.quiet).opacity(0.16), in: .capsule)
                        .lineLimit(1).fixedSize()
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.quiet)
            }
            .font(.system(size: 13)).padding(.horizontal, 10).frame(width: 260, height: 28)
            .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.line) }
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    /// What is never sent: the built-in kinds, your own patterns, and the field to add one.
    @ViewBuilder private var hidden: some View {
        divider
        ForEach(Secrets.kinds) { kind in
            row(kind.name, height: 34) { code(kind.example).foregroundStyle(Color.quiet) }
            divider
        }
        ForEach(app.patterns, id: \.self) { pattern in
            HStack(spacing: 8) {
                code(pattern).foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                Text("Yours").font(.system(size: 11)).foregroundStyle(Color.quiet)
                Button { app.removePattern(pattern) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.quiet)
                        .frame(width: 20, height: 20).background(Color.ink.opacity(0.06), in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).help("Remove this pattern").accessibilityLabel("Remove \(pattern)")
            }
            .padding(.horizontal, 12).frame(minHeight: 34)
            divider
        }
        adder
    }

    /// Where a new pattern is typed.
    private var adder: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                TextField("Add a pattern, like ^ORD-\\d+", text: $draft)
                    .textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).autocorrectionDisabled()
                    .padding(.horizontal, 8).frame(height: 28)
                    .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(complaint == nil ? Color.line : Color.accent.opacity(0.6)) }
                    .onSubmit(add)
                    .onChange(of: draft) { complaint = nil }
                Button("Add", action: add).controlSize(.small).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let complaint { Text(complaint).font(.system(size: 11)).foregroundStyle(Color.accent) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func add() {
        complaint = app.addPattern(draft)
        if complaint == nil { draft = "" }
    }

    private func code(_ text: String) -> some View {
        Text(text).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
    }

    private var divider: some View { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 12) }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
            content()
        }
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
    }

    private func row(_ title: String, height: CGFloat = 44, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(Color.ink)
            Spacer()
            control()
        }
        .padding(.horizontal, 12).frame(minHeight: height)
    }
}

/// Shows a shortcut. Click it, then press the keys you want instead.
struct ShortcutRecorder: View {
    let app: Hunch
    let image: Bool
    @State var listening = false
    @State private var complaint: String?
    @State private var monitor: Any?

    private var shortcut: Shortcut { image ? app.imageShortcut : app.shortcut }
    private var taken: Bool { image ? app.taken.image : app.taken.text }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button { listening ? stop() : start() } label: {
                HStack(spacing: 2) {
                    if listening {
                        Text("Press the keys").font(.system(size: 12)).foregroundStyle(Color.quiet)
                        Spacer()
                        Keycap(label: "esc")
                    } else {
                        ForEach(Array(shortcut.keys.enumerated()), id: \.offset) { Keycap(label: $0.element) }
                        Spacer()
                        Text("Change").font(.system(size: 11)).foregroundStyle(Color.quiet)
                    }
                }
                .padding(.horizontal, 6).padding(.trailing, 4).frame(width: 230, height: 28)
                .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(listening ? Color.ink.opacity(0.5) : Color.line) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(shortcut.name). Click to change")
            if let note = complaint ?? (taken && !listening ? "Another app is using this shortcut" : nil) {
                Text(note).font(.system(size: 11)).foregroundStyle(Color.accent)
            }
        }
        .padding(.vertical, 8)
        .onDisappear(perform: stop)
    }

    private func start() {
        (listening, complaint, app.recording) = (true, nil, true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let (code, flags, characters) = (event.keyCode, event.modifierFlags, event.charactersIgnoringModifiers)
            MainActor.assumeIsolated { pressed(Shortcut(keyCode: code, flags: flags, characters: characters), code: code) }
            return nil
        }
    }

    private func pressed(_ new: Shortcut, code: UInt16) {
        if Int(code) == kVK_Escape, new.modifiers == 0 { return stop() }
        if let problem = new.problem {
            complaint = problem
        } else if new.key == (image ? app.shortcut : app.imageShortcut).key, new.modifiers == (image ? app.shortcut : app.imageShortcut).modifiers {
            complaint = image ? "That's the text shortcut" : "That's the image shortcut"
        } else {
            if image { app.imageShortcut = new } else { app.shortcut = new }
            stop()
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard listening else { return }
        (listening, app.recording) = (false, false)
    }
}
