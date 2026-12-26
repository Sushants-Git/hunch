import HunchCore
import SwiftUI

struct SetupView: View {
    enum Step: Int, CaseIterable { case allow, connect, copy, paste, keys }

    let app: AppModel
    let finish: () -> Void
    var resize: (CGFloat) -> Void = { _ in }
    @State var step = Step.allow
    /// Someone who already set Hunch up and only lost a permission sees the allow step by itself.
    var showsOnlyPermissions = false
    @State private var triedBothShortcuts = false
    @State var pressedCommandV = false

    /// Whether Grant has been pressed. From then on the screen says how to add Hunch by hand.
    @State private var hasRequestedAccess = false
    @State private var keyMonitor: Any?
    /// What Hunch stamps on its own paste presses.
    static let ownPasteMarker: Int64 = 0x48_55_4E_43
    /// When Hunch last pasted. A second way to know a press is its own, in case the stamp is lost on the way.
    static var lastPasteDate = Date.distantPast

    /// On the practice screen a plain ⌘V would paste the last copy and teach nothing: stop it and point at the real key.
    private func setCommandVBlocked(_ isBlocked: Bool) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = !isBlocked ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let vKeyCode: UInt16 = 9
            let isCommandOnly = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            let isHunchsOwnPaste = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.ownPasteMarker
                || Date.now.timeIntervalSince(Self.lastPasteDate) < 1
            guard isCommandOnly, event.keyCode == vKeyCode, !isHunchsOwnPaste else { return event }
            pressedCommandV = true
            return nil
        }
    }

    @State var practiceTexts = ["", "", ""]
    /// Which samples were copied in this window. An old copy of the same text doesn't count.
    @State var copiedSampleIndices: Set<Int> = []
    @FocusState private var focusedPracticeField: Int?

    static let samples = [
        (symbol: "envelope", label: "Email", text: "sam@example.com"),
        (symbol: "link", label: "Website", text: "https://example.com/sam"),
        (symbol: "house", label: "Address", text: "14 Hill Road, Bandra West"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if step == .keys {
                    KeysView(app: app) { triedBothShortcuts = $0 }
                } else {
                    Text(title).font(.system(size: 20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.ink)
                }
                if let subtitle {
                    // The nudge lies over the subtitle's own line, so this screen is spaced exactly like the others.
                    let showsNudge = pressedCommandV && step == .paste
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.quiet).opacity(showsNudge ? 0 : 1).padding(.top, 4)
                        .overlay(alignment: .leading) {
                            if showsNudge { commandVNudge.fixedSize().offset(y: 4).transition(.opacity) }
                        }
                        .animation(.settle, value: showsNudge)
                }
                Group {
                    switch step {
                    case .allow:
                        card {
                            permissionRow(
                                symbol: "keyboard", title: "Accessibility", detail: "To paste",
                                isGranted: app.canPaste, permission: .accessibility)
                            divider
                            permissionRow(
                                symbol: "macwindow", title: "Screen Recording", detail: "To see the field",
                                isGranted: app.canCaptureScreen, permission: .screen)
                        }
                    case .connect:
                        ConnectView(app: app)
                    case .copy:
                        card {
                            ForEach(0..<3) { index in
                                if index > 0 { divider }
                                sampleRow(index)
                            }
                        }
                    case .paste:
                        VStack(spacing: 8) { ForEach(0..<3) { practiceField($0) } }
                    case .keys:
                        EmptyView()
                    }
                }
                .padding(.top, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28).padding(.top, 52).padding(.bottom, 28)

            if !showsOnlyPermissions {
                Rectangle().fill(Color.line).frame(height: 1)
                HStack(spacing: 6) {
                    ForEach(Step.allCases, id: \.self) {
                        Circle().fill(Color.ink.opacity($0 == step ? 0.9 : 0.18)).frame(width: 6, height: 6)
                    }
                    Spacer()
                    if step != .allow { Button("Back") { moveStep(by: -1) }.buttonStyle(QuietButton()) }
                    if !isStepDone, step == .connect || step == .keys {
                        Button("Skip") { step == .keys ? finish() : moveStep(by: 1) }.buttonStyle(QuietButton())
                    }
                    let isLastStep = step == .keys
                    Button(isLastStep ? "Done" : "Continue") { isLastStep ? finish() : moveStep(by: 1) }
                        .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!isStepDone)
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
            if step == .connect, app.connectionStatus == .unknown { app.verifyConnection() }
            if step == .paste { focusedPracticeField = 0 }
        }
        .onChange(of: focusedPracticeField) {
            app.focusedFieldHint = focusedPracticeField.map { "field label: \(Self.samples[$0].label)" }
        }
        .onDisappear {
            app.focusedFieldHint = nil
            setCommandVBlocked(false)
        }
        .onChange(of: step, initial: true) { setCommandVBlocked(step == .paste) }
        .onChange(of: practiceTexts) { pressedCommandV = false }
        // With only permissions to show, there is nothing to press afterwards:
        // show both ticks for a moment, then get out of the way.
        .task(id: app.hasPermissions) {
            guard showsOnlyPermissions, app.hasPermissions else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { finish() }
        }
    }

    private var title: String {
        switch step {
        case .allow: "Allow access"
        case .connect: "Connect a model"
        case .copy: "Copy these three"
        case .paste: "Press \(app.textShortcut.name) in a field"
        case .keys: ""
        }
    }

    /// macOS 27.3 stopped listing apps that ask for Accessibility, so there the person adds Hunch by hand.
    private static var grantHint: String {
        if #available(macOS 27.3, *) { return "Click + under the list and pick Hunch. Allow it for all apps." }
        return "Switch Hunch on in the list. Not there? Click + and pick it."
    }

    private var subtitle: String? {
        switch step {
        case .allow: hasRequestedAccess && !app.hasPermissions ? Self.grantHint : nil
        case .copy, .keys: nil
        case .connect: "It does the guessing."
        case .paste: "Hunch figures out which copy goes where."
        }
    }

    private var isStepDone: Bool {
        switch step {
        case .allow: app.hasPermissions
        case .connect: app.isConnected
        case .copy: copiedSampleIndices.count == 3
        case .paste: true
        case .keys: triedBothShortcuts
        }
    }

    private var commandVNudge: some View {
        HStack(spacing: 7) {
            Text("Almost! Here it's").foregroundStyle(Color.ink)
            HStack(spacing: 2) {
                ForEach(Array(app.textShortcut.keyLabels.enumerated()), id: \.offset) { Keycap(label: $0.element) }
            }
            Text("not ⌘V").foregroundStyle(Color.quiet)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.leading, 10).padding(.trailing, 12).frame(height: 26)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.card).shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.ink.opacity(0.14))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Almost. Here it's \(app.textShortcut.name), not Command V.")
    }

    private func moveStep(by offset: Int) {
        if let newStep = Step(rawValue: step.rawValue + offset) { step = newStep }
    }

    private var divider: some View { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 52) }

    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(spacing: 0) { rows() }
            .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
    }

    private func permissionRow(
        symbol: String, title: String, detail: String?, isGranted: Bool, permission: Permission
    ) -> some View {
        HStack(spacing: 12) {
            Glyph(symbol).font(.system(size: 13)).foregroundStyle(Color.ink)
                .frame(width: 28, height: 28).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Color.quiet) }
            }
            Spacer()
            if isGranted {
                Glyph("checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.good).accessibilityLabel("Done")
            } else {
                Button("Grant") {
                    hasRequestedAccess = true
                    permission.request()
                }
                .buttonStyle(SoftButton())
            }
        }
        .padding(.horizontal, 12).frame(height: 50)
    }

    private func sampleRow(_ index: Int) -> some View {
        let sample = Self.samples[index]
        let isCopied = copiedSampleIndices.contains(index)
        return HStack(spacing: 12) {
            Glyph(sample.symbol).font(.system(size: 13)).foregroundStyle(Color.ink)
                .frame(width: 28, height: 28).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 7, style: .continuous))
            Text(sample.text).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer()
            Button {
                app.copy(Clip(.text(sample.text), app: "Hunch"))
                _ = copiedSampleIndices.insert(index)
            } label: {
                // The copy icon turns into the tick where it stands: one blurs out as the other sharpens in.
                ZStack {
                    Image(systemName: "square.on.square").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
                        .opacity(isCopied ? 0 : 1).blur(radius: isCopied ? 4 : 0).scaleEffect(isCopied ? 0.6 : 1)
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.good)
                        .opacity(isCopied ? 1 : 0).blur(radius: isCopied ? 0 : 4).scaleEffect(isCopied ? 1 : 0.6)
                }
                .frame(width: 30, height: 28)
                .background(
                    (isCopied ? Color.good : Color.ink).opacity(isCopied ? 0.16 : 0.07), in: .rect(cornerRadius: 7, style: .continuous))
                .contentShape(.rect)
                .animation(.easeOut(duration: 0.16), value: isCopied)
            }
            .buttonStyle(PressDown()).accessibilityLabel(isCopied ? "Copied \(sample.label)" : "Copy \(sample.label)")
        }
        .padding(.horizontal, 12).frame(height: 50)
    }

    private func practiceField(_ index: Int) -> some View {
        let sample = Self.samples[index]
        let isFocused = focusedPracticeField == index
        return HStack(spacing: 10) {
            Glyph(sample.symbol).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(width: 18)
            Text(sample.label).font(.system(size: 13)).foregroundStyle(Color.quiet).frame(width: 60, alignment: .leading)
            TextField("", text: $practiceTexts[index])
                .textFieldStyle(.plain).font(.system(size: 13)).focused($focusedPracticeField, equals: index)
            if practiceTexts[index] == sample.text { Glyph("checkmark.circle.fill").foregroundStyle(Color.good) }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(Color.card, in: .rect(cornerRadius: 8, style: .continuous))
        // Anywhere on the row focuses the field, the icon and the name included.
        .contentShape(.rect).onTapGesture { focusedPracticeField = index }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isFocused ? Color.ink.opacity(0.4) : Color.line)
        }
    }
}

enum Permission {
    // The case names are part of the "asked.<case>" UserDefaults keys.
    case accessibility, screen

    private static var requestedThisLaunch: Set<Permission> = []

    /// The first Grant only asks macOS: its prompt has its own button to System Settings, and opening
    /// Settings as well leaves that prompt behind. macOS won't ask twice, so later Grants open Settings.
    /// macOS 27.3 shows no prompt for Accessibility at all, so there the first Grant opens Settings too.
    func request() {
        let askedKey = "asked.\(self)"
        // The Accessibility prompt comes back every launch; the Screen Recording one only ever shows once.
        let hasAskedBefore = Self.requestedThisLaunch.contains(self)
            || (self == .screen && UserDefaults.standard.bool(forKey: askedKey))
        Self.requestedThisLaunch.insert(self)
        UserDefaults.standard.set(true, forKey: askedKey)
        guard hasAskedBefore else {
            switch self {
            case .accessibility:
                AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                if #available(macOS 27.3, *) { openSystemSettings() }
            case .screen:
                CGRequestScreenCaptureAccess()
            }
            return
        }
        // Asking again shows nothing, but it puts Hunch back in the Screen Recording list if macOS has forgotten it.
        if self == .screen { CGRequestScreenCaptureAccess() }
        openSystemSettings()
    }

    private func openSystemSettings() {
        let pane = self == .screen ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
