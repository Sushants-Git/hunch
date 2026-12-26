import Carbon.HIToolbox
import HunchCore
import SwiftUI

struct SettingsView: View {
    @Bindable var app: AppModel
    @State var patternDraft = ""
    @State var patternProblem: String?

    @State private var showsNeverSent = false

    /// How tall everything is, so the window can be exactly that tall, or scroll on a small screen.
    @State private var contentHeight: CGFloat = 640

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 460, height: min(contentHeight, (NSScreen.main?.visibleFrame.height ?? 800) - 60))
        .background(Color.paper)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 22) {
            if app.isLocked { card { LockedView(app: app) } }
            section("Model") {
                ConnectView(app: app, compact: true)
                card { row("Model") { modelMenu } }
            }
            section("Shortcuts") {
                card {
                    row("Paste the right text") { ShortcutRecorder(app: app, isForImages: false) }
                    divider
                    row("Paste the right image") { ShortcutRecorder(app: app, isForImages: true) }
                }
            }
            section("Never sent") {
                card {
                    Button { showsNeverSent.toggle() } label: {
                        row("Keys, passwords and secrets", height: 40) {
                            if !app.patterns.isEmpty {
                                Text("+ \(app.patterns.count) of yours").font(.system(size: 11)).foregroundStyle(Color.quiet)
                            }
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.quiet)
                                .rotationEffect(.degrees(showsNeverSent ? 90 : 0))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsNeverSent ? "Hide what is never sent" : "Show what is never sent")
                    if showsNeverSent { neverSentList }
                }
                Text(showsNeverSent
                    ? "Copies like these stay on your Mac. The model is only told that something is hidden. Add a pattern (a regular expression) for anything else you never want sent, such as an order number or an internal ID."
                    : "Copies like these stay on your Mac. Open this to see them or add your own.")
                    .font(.system(size: 11)).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            section("General") {
                card {
                    row("Start at login") {
                        Toggle("Start at login", isOn: $app.startsAtLogin).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
            }
            Text("Each press sends a picture of the front window and your recent copies to \(app.connection.company), so it can pick one. Copies under Never sent are left out, and copies from password managers are never recorded. Your copies are saved on this Mac, encrypted.")
                .font(.system(size: 11)).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 24)
        .frame(width: 460)
    }

    private var selectedModel: ModelChoice? { app.availableModels.first { $0.id == app.modelID } }

    private var modelMenu: some View {
        Menu {
            ForEach(app.availableModels) { model in
                Button { app.useModel(model.id) } label: {
                    Text(model.name)
                    if !model.note.isEmpty { Text(model.note) }
                    if model.id == app.modelID { Image(systemName: "checkmark") }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedModel?.name ?? app.modelID).foregroundStyle(Color.ink).lineLimit(1)
                if let note = selectedModel?.note, !note.isEmpty {
                    let noteColor = note == "Recommended" ? Color.good : Color.quiet
                    Text(note).font(.system(size: 10, weight: .semibold)).foregroundStyle(noteColor)
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(noteColor.opacity(0.16), in: .capsule)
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

    @ViewBuilder private var neverSentList: some View {
        divider
        ForEach(Secrets.kinds) { kind in
            row(kind.name, height: 34) { monospaced(kind.example).foregroundStyle(Color.quiet) }
            divider
        }
        ForEach(app.patterns, id: \.self) { pattern in
            HStack(spacing: 8) {
                monospaced(pattern).foregroundStyle(Color.ink)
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
        patternEntry
    }

    private var patternEntry: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                TextField("Add a pattern, like ^ORD-\\d+", text: $patternDraft)
                    .textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).autocorrectionDisabled()
                    .padding(.horizontal, 8).frame(height: 28)
                    .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(patternProblem == nil ? Color.line : Color.accent.opacity(0.6))
                    }
                    .onSubmit(addPattern)
                    .onChange(of: patternDraft) { patternProblem = nil }
                Button("Add", action: addPattern).controlSize(.small)
                    .disabled(patternDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let patternProblem { Text(patternProblem).font(.system(size: 11)).foregroundStyle(Color.accent) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func addPattern() {
        patternProblem = app.addPattern(patternDraft)
        if patternProblem == nil { patternDraft = "" }
    }

    private func monospaced(_ text: String) -> some View {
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

struct ShortcutRecorder: View {
    let app: AppModel
    let isForImages: Bool
    @State var isListening = false
    @State private var problem: String?
    @State private var keyMonitor: Any?

    private var shortcut: Shortcut { isForImages ? app.imageShortcut : app.textShortcut }
    private var otherShortcut: Shortcut { isForImages ? app.textShortcut : app.imageShortcut }
    private var isHeldByAnotherApp: Bool { isForImages ? app.unavailableShortcuts.image : app.unavailableShortcuts.text }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button { isListening ? stopListening() : startListening() } label: {
                HStack(spacing: 2) {
                    if isListening {
                        Text("Press the keys").font(.system(size: 12)).foregroundStyle(Color.quiet)
                        Spacer()
                        Keycap(label: "esc")
                    } else {
                        ForEach(Array(shortcut.keyLabels.enumerated()), id: \.offset) { Keycap(label: $0.element) }
                        Spacer()
                        Text("Change").font(.system(size: 11)).foregroundStyle(Color.quiet)
                    }
                }
                .padding(.horizontal, 6).padding(.trailing, 4).frame(width: 230, height: 28)
                .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isListening ? Color.ink.opacity(0.5) : Color.line)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(shortcut.name). Click to change")
            if let note = problem ?? (isHeldByAnotherApp && !isListening ? "Another app is using this shortcut" : nil) {
                Text(note).font(.system(size: 11)).foregroundStyle(Color.accent)
            }
        }
        .padding(.vertical, 8)
        .onDisappear(perform: stopListening)
    }

    private func startListening() {
        isListening = true
        problem = nil
        app.isRecordingShortcut = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags
            let characters = event.charactersIgnoringModifiers
            MainActor.assumeIsolated {
                handle(Shortcut(keyCode: keyCode, flags: flags, characters: characters), keyCode: keyCode)
            }
            return nil
        }
    }

    private func handle(_ pressed: Shortcut, keyCode: UInt16) {
        if Int(keyCode) == kVK_Escape, pressed.modifiers == 0 { return stopListening() }
        if let shortcutProblem = pressed.problem {
            problem = shortcutProblem
        } else if pressed.key == otherShortcut.key, pressed.modifiers == otherShortcut.modifiers {
            problem = isForImages ? "That's the text shortcut" : "That's the image shortcut"
        } else {
            if isForImages { app.imageShortcut = pressed } else { app.textShortcut = pressed }
            stopListening()
        }
    }

    private func stopListening() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        guard isListening else { return }
        isListening = false
        app.isRecordingShortcut = false
    }
}
