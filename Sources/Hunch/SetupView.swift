import HunchCore
import SwiftUI

/// First run, five short steps: allow, connect, copy three things, press the key, then the two keys to remember.
struct SetupView: View {
    enum Step: Int, CaseIterable { case allow, connect, copy, paste, keys }

    let app: Hunch
    let finish: () -> Void
    /// Tells the window how tall this step is, so it can fit it.
    var resize: (CGFloat) -> Void = { _ in }
    @State var step = Step.allow
    /// Someone who already set Hunch up and only lost a permission sees the allow step by itself.
    var alone = false
    /// Both shortcuts were pressed on the last screen.
    @State private var keysDone = false
    /// They pressed ⌘V on the practice screen, out of habit.
    @State var wrongKey = false

    /// Whether Grant has been pressed. From then on the screen says how to add Hunch by hand.
    @State private var askedAccess = false
    @State private var watching: Any?
    /// What Hunch stamps on its own paste presses.
    static let ownPaste: Int64 = 0x48_55_4E_43
    /// When Hunch last pasted. A second way to know a press is its own, in case the stamp is lost on the way.
    static var pastedAt = Date.distantPast

    /// On the practice screen a plain ⌘V would paste the last copy and teach nothing: stop it and point at the real key.
    private func watch(_ on: Bool) {
        if let watching { NSEvent.removeMonitor(watching) }
        watching = !on ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            let own = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.ownPaste || Date.now.timeIntervalSince(Self.pastedAt) < 1
            guard command, event.keyCode == 9, !own else { return event }
            wrongKey = true
            return nil
        }
    }
    @State var typed = ["", "", ""]
    /// Which samples were copied in this window. An old copy of the same text doesn't count.
    @State var copied: Set<Int> = []
    @FocusState private var focus: Int?

    static let samples = [
        (symbol: "envelope", label: "Email", text: "sam@example.com"),
        (symbol: "link", label: "Website", text: "https://example.com/sam"),
        (symbol: "house", label: "Address", text: "14 Hill Road, Bandra West"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if step == .keys { keys } else { Text(title).font(.system(size: 20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.ink) }
                if let subtitle {
                    // The nudge lies over the subtitle's own line, so this screen is spaced exactly like the others.
                    let nudging = wrongKey && step == .paste
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.quiet).opacity(nudging ? 0 : 1).padding(.top, 4)
                        .overlay(alignment: .leading) { if nudging { nudge.fixedSize().offset(y: 4).transition(.opacity) } }
                        .animation(.settle, value: nudging)
                }
                Group {
                    switch step {
                    case .allow: card { permission("keyboard", "Accessibility", "To paste", app.canPaste, .accessibility); divider; permission("macwindow", "Screen Recording", "To see the field", app.canLook, .screen) }
                    case .connect: ConnectView(app: app)
                    case .copy: card { ForEach(0..<3) { i in if i > 0 { divider }; sample(i) } }
                    case .paste: VStack(spacing: 8) { ForEach(0..<3) { field($0) } }
                    case .keys: EmptyView()
                    }
                }
                .padding(.top, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28).padding(.top, 52).padding(.bottom, 28)

            if !alone {
            Rectangle().fill(Color.line).frame(height: 1)
            HStack(spacing: 6) {
                if !alone { ForEach(Step.allCases, id: \.self) { Circle().fill(Color.ink.opacity($0 == step ? 0.9 : 0.18)).frame(width: 6, height: 6) } }
                Spacer()
                if step != .allow { Button("Back") { go(-1) }.buttonStyle(QuietButton()) }
                if !done, step == .connect || step == .keys { Button("Skip") { step == .keys ? finish() : go(1) }.buttonStyle(QuietButton()) }
                Button(step == .keys || alone ? "Done" : "Continue") { step == .keys || alone ? finish() : go(1) }
                    .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!done)
            }
            .padding(.leading, 28).padding(.trailing, 16).frame(height: 56)
            }
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { resize($0) })
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.paper)
        .ignoresSafeArea()
        .onChange(of: step, initial: true) {
            if step == .connect, app.link == .unknown { app.verify() }
            if step == .paste { focus = 0 }
        }
        .onChange(of: focus) { app.hint = focus.map { "field label: \(Self.samples[$0].label)" } }
        .onDisappear { app.hint = nil; watch(false) }
        .onChange(of: step, initial: true) { watch(step == .paste) }
        .onChange(of: typed) { wrongKey = false }
        // Alone, there is nothing to press afterwards: show both ticks for a moment, then get out of the way.
        .task(id: app.ready) {
            guard alone, app.ready else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { finish() }
        }
    }

    private var title: String {
        switch step {
        case .allow: "Allow access"
        case .connect: "Connect a model"
        case .copy: "Copy these three"
        case .paste: "Press \(app.shortcut.name) in a field"
        case .keys: ""
        }
    }

    private var subtitle: String? {
        switch step {
        case .allow: askedAccess && !(app.canPaste && app.canLook) ? "Not in the list? Click + under it and pick Hunch." : nil
        case .copy, .keys: nil
        case .connect: "It does the guessing."
        case .paste: "Hunch figures out which copy goes where."
        }
    }

    /// Whether this step's job is finished.
    private var done: Bool {
        switch step {
        case .allow: app.ready
        case .connect: app.connected
        case .copy: copied.count == 3
        case .paste: true
        case .keys: keysDone
        }
    }

    /// A friendly correction for pressing ⌘V out of habit: the right keys, shown as keys.
    private var nudge: some View {
        HStack(spacing: 7) {
            Text("Almost! Here it's").foregroundStyle(Color.ink)
            HStack(spacing: 2) { ForEach(Array(app.shortcut.keys.enumerated()), id: \.offset) { Keycap(label: $0.element) } }
            Text("not ⌘V").foregroundStyle(Color.quiet)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.leading, 10).padding(.trailing, 12).frame(height: 26)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.card).shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.ink.opacity(0.14))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Almost. Here it's \(app.shortcut.name), not Command V.")
    }

    /// The last screen: nothing but the two shortcuts, as keys to try.
    private var keys: some View { KeysView(app: app) { keysDone = $0 } }

    private func go(_ by: Int) {
        if let next = Step(rawValue: step.rawValue + by) { step = next }
    }

    private var divider: some View { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 52) }

    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(spacing: 0) { rows() }
            .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
    }

    private func line(_ symbol: String, _ title: String, _ detail: String?, isDone: Bool, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Glyph(symbol).font(.system(size: 13)).foregroundStyle(Color.ink)
                .frame(width: 28, height: 28).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Color.quiet) }
            }
            Spacer()
            if isDone {
                Glyph("checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.good).accessibilityLabel("Done")
            } else {
                Button(button, action: action).buttonStyle(SoftButton())
            }
        }
        .padding(.horizontal, 12).frame(height: 50)
    }

    private func permission(_ symbol: String, _ title: String, _ detail: String, _ granted: Bool, _ permission: Permission) -> some View {
        line(symbol, title, detail, isDone: granted, "Grant") { askedAccess = true; permission.request() }
    }

    private func sample(_ index: Int) -> some View {
        let sample = Self.samples[index]
        let done = copied.contains(index)
        return HStack(spacing: 12) {
            Glyph(sample.symbol).font(.system(size: 13)).foregroundStyle(Color.ink)
                .frame(width: 28, height: 28).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 7, style: .continuous))
            Text(sample.text).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer()
            // One button, one place: the copy icon turns into the tick where it stands.
            Button {
                app.copy(Clip(.text(sample.text), app: "Hunch"))
                _ = copied.insert(index)
            } label: {
                // Both icons sit in the same spot: one blurs out as the other sharpens in.
                ZStack {
                    Image(systemName: "square.on.square").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
                        .opacity(done ? 0 : 1).blur(radius: done ? 4 : 0).scaleEffect(done ? 0.6 : 1)
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.good)
                        .opacity(done ? 1 : 0).blur(radius: done ? 0 : 4).scaleEffect(done ? 1 : 0.6)
                }
                .frame(width: 30, height: 28)
                .background((done ? Color.good : Color.ink).opacity(done ? 0.16 : 0.07), in: .rect(cornerRadius: 7, style: .continuous))
                .contentShape(.rect)
                .animation(.easeOut(duration: 0.16), value: done)
            }
            .buttonStyle(PressDown()).accessibilityLabel(done ? "Copied \(sample.label)" : "Copy \(sample.label)")
        }
        .padding(.horizontal, 12).frame(height: 50)
    }

    private func field(_ index: Int) -> some View {
        let sample = Self.samples[index]
        return HStack(spacing: 10) {
            Glyph(sample.symbol).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(width: 18)
            Text(sample.label).font(.system(size: 13)).foregroundStyle(Color.quiet).frame(width: 60, alignment: .leading)
            TextField("", text: $typed[index]).textFieldStyle(.plain).font(.system(size: 13)).focused($focus, equals: index)
            if typed[index] == sample.text { Glyph("checkmark.circle.fill").foregroundStyle(Color.good) }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(Color.card, in: .rect(cornerRadius: 8, style: .continuous))
        // Anywhere on the row counts, the icon and the name included.
        .contentShape(.rect).onTapGesture { focus = index }
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(focus == index ? Color.ink.opacity(0.4) : Color.line) }
    }
}

enum Permission {
    case accessibility, screen

    private static var asked: Set<Permission> = []

    /// The first Grant only asks macOS: its prompt has its own button to System Settings, and opening
    /// Settings as well leaves that prompt behind. macOS won't ask twice, so later Grants open Settings.
    /// macOS 27 shows no prompt for Accessibility at all, so there the first Grant opens Settings too.
    func request() {
        let key = "asked.\(self)"
        // The Accessibility prompt comes back every launch; the Screen Recording one only ever shows once.
        let before = Self.asked.contains(self) || (self == .screen && UserDefaults.standard.bool(forKey: key))
        Self.asked.insert(self)
        UserDefaults.standard.set(true, forKey: key)
        guard before else {
            switch self {
            case .accessibility:
                AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                if #available(macOS 27, *) { openSettings() }
            case .screen: CGRequestScreenCaptureAccess()
            }
            return
        }
        // Asking again shows nothing, but it puts Hunch back in the Screen Recording list if macOS has forgotten it.
        if self == .screen { CGRequestScreenCaptureAccess() }
        openSettings()
    }

    private func openSettings() {
        let pane = self == .screen ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
}
