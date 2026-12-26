import AppKit
import HunchCore
import SwiftUI

/// Ways to check the app without touching the user's clipboard, screen or focus.
enum Checks {
    /// A pretend Mac for the self-test: an email field, and one more copy made mid-thought.
    private final class FakeSystem: SystemAccess {
        var pendingCopies = ["late copy", "sam@example.com", "14 Hill Road, Mumbai", "https://example.com/invite"]
        var pastedClips: [Clip] = []
        var fieldDescription = "window: Your profile\nfield role: text field\nfield title: Email address"
        let frontProcessID: pid_t = 1
        let canPaste = true, canCaptureScreen = true
        func currentPasteTarget() -> PasteTarget { PasteTarget(processID: 1, appName: "Safari", fieldDescription: fieldDescription) }
        func screenshot(of target: PasteTarget) async -> Data? { nil }
        func copyToClipboard(_ clip: Clip, thenPaste: Bool) { if thenPaste { pastedClips.append(clip) } }
        func newClip() -> Clip? { pendingCopies.popLast().map { Clip(.text($0), app: "Mail") } }
    }

    static func selfTest() async -> Bool {
        let system = FakeSystem()
        let app = AppModel(system: system, defaults: UserDefaults(suiteName: "hunch.selftest")!)
        app.modelClient.warmUp()
        defer { app.modelClient.stop() }
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<2 { app.recordNewClip() }
        let textGuessStart = ContinuousClock.now
        // Takes in the third copy itself.
        app.startGuess()
        guard app.pill == .looking else { print("FAIL: no pill"); return false }
        // The late copy, made while the model thinks.
        app.recordNewClip()
        await waitForAnswer(app)
        let textGuessDuration = ContinuousClock.now - textGuessStart
        let pillAfterTextGuess = app.pill
        // The model may be unsure with no picture to go on. Then the right clip must be first in the list.
        if case .pick = pillAfterTextGuess { app.choose(0) }
        let pastedRightText = system.pastedClips.map(\.title) == ["sam@example.com"]
            && app.history.clips.first?.title == "late copy"
        try? await Task.sleep(for: .seconds(3))
        let pillWentAway = app.pill == nil

        // Escape while it's thinking: nothing may be pasted afterwards.
        app.startGuess()
        try? await Task.sleep(for: .milliseconds(150))
        app.dismiss()
        try? await Task.sleep(for: .seconds(3))
        let escapeStoppedIt = app.pill == nil && system.pastedClips.count == 1

        // The image key: copied images, one of which is what the conversation asks for.
        system.fieldDescription = "window: Slack, #finance\nfield role: text field\nplaceholder: Reply to Priya: can you send me the revenue chart?"
        app.copy(Clip(.image(png: titledImage("Lunch menu", bars: false), width: 600, height: 400), app: "Preview"))
        app.copy(Clip(.image(png: titledImage("Revenue by quarter", bars: true), width: 600, height: 400), app: "Numbers"))
        app.copy(Clip(.image(png: titledImage("Office seating plan", bars: false), width: 600, height: 400), app: "Preview"))
        app.startGuess(images: true)
        await waitForAnswer(app)
        if case .pick = app.pill { app.choose(0) }
        let pastedChart = system.pastedClips.last?.app == "Numbers"
        print("image key: \(pastedChart ? "PASS" : "FAIL"), pasted the image from \(system.pastedClips.last?.app ?? "nowhere"); ended on \(String(describing: app.pill).prefix(60))")
        guard pastedChart else { return false }

        // "The after one": two steps of the same flow, told apart by what they show and when they were copied.
        system.fieldDescription = "window: Slack, #design\nfield role: text field\ntyped so far: Hey i need the after ss of the flow"
        app.forgetHistory()
        app.copy(Clip(
            .image(png: titledImage("Checkout: enter card", bars: false), width: 600, height: 400), app: "Chrome",
            date: .now.addingTimeInterval(-300)))
        app.copy(Clip(
            .image(png: titledImage("Checkout: enter card", bars: true), width: 600, height: 400), app: "Chrome",
            date: .now.addingTimeInterval(-20)))
        app.startGuess(images: true)
        await waitForAnswer(app)
        let pastedLaterImage = didPasteUnasked(app)
            && system.pastedClips.last?.date ?? .distantPast > .now.addingTimeInterval(-100)
        print("after one: \(pastedLaterImage ? "PASS" : "FAIL"); ended on \(String(describing: app.pill).prefix(50))")
        guard pastedLaterImage else { return false }

        // The label is written in the screenshots themselves, small, and the newest copy is not the answer.
        system.fieldDescription = "window: Notes\nfield role: text entry area\ntyped so far: After ss"
        app.forgetHistory()
        for (label, secondsAgo) in [("Before", 36.0), ("After", 34), ("Mobile", 30)] {
            app.copy(Clip(
                .image(png: labelledScreenshot(label), width: 2560, height: 1640), app: label,
                date: .now.addingTimeInterval(-secondsAgo)))
        }
        let labelGuessStart = ContinuousClock.now
        app.startGuess(images: true)
        await waitForAnswer(app)
        let readLabel = didPasteUnasked(app) && system.pastedClips.last?.app == "After"
        print("label in image: \(readLabel ? "PASS" : "FAIL") in \(ContinuousClock.now - labelGuessStart); ended on \(String(describing: app.pill).prefix(40)); pasted \(system.pastedClips.last?.app ?? "")")
        guard readLabel else { return false }

        let passed = pastedRightText && pillWentAway && escapeStoppedIt
        print("\(passed ? "PASS" : "FAIL"): pasted \(system.pastedClips.map(\.title)) in \(textGuessDuration); pill left: \(pillWentAway); escape stops it: \(escapeStoppedIt); ended on \(String(describing: pillAfterTextGuess).prefix(160))")
        return passed
    }

    private static func waitForAnswer(_ app: AppModel) async {
        while app.pill == .looking { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static func didPasteUnasked(_ app: AppModel) -> Bool {
        if case .pasted = app.pill { true } else { false }
    }

    private static func makeBitmap(width: Int, height: Int) -> NSBitmapImageRep {
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    }

    /// A full-size screenshot of the same page each time, told apart only by a small label at the top.
    private static func labelledScreenshot(_ label: String) -> Data {
        let bitmap = makeBitmap(width: 2560, height: 1640)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(white: 0.1, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: 2560, height: 1640).fill()
        NSColor(white: 0.96, alpha: 1).setFill()
        CGRect(x: 60, y: 60, width: 2440, height: 1460).fill()
        label.draw(
            at: CGPoint(x: 1240, y: 1560),
            withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.white])
        "Join the hackathon".draw(
            at: CGPoint(x: 1100, y: 1100),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 36), .foregroundColor: NSColor.black])
        NSColor.systemGreen.setFill()
        CGRect(x: 1180, y: 780, width: 200, height: 240).fill()
        NSColor.systemBlue.setFill()
        CGRect(x: 1080, y: 660, width: 400, height: 70).fill()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }

    /// A plain picture with a title, and a bar chart if asked.
    private static func titledImage(_ title: String, bars: Bool) -> Data {
        let bitmap = makeBitmap(width: 600, height: 400)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 600, height: 400).fill()
        title.draw(
            at: CGPoint(x: 40, y: 330),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34), .foregroundColor: NSColor.black])
        if bars {
            NSColor.systemBlue.setFill()
            for (index, height) in [90.0, 140, 120, 230].enumerated() {
                CGRect(x: 70 + Double(index) * 120, y: 50, width: 80, height: height).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }

    private final class StaticSystem: SystemAccess {
        var hasPermissions = true
        /// Overrides `hasPermissions` for pasting alone, to show one permission granted and one not.
        var canPasteOverride: Bool?
        var frontProcessID: pid_t { 1 }
        var canPaste: Bool { canPasteOverride ?? hasPermissions }
        var canCaptureScreen: Bool { hasPermissions }
        func currentPasteTarget() -> PasteTarget { PasteTarget() }
        func screenshot(of target: PasteTarget) async -> Data? { nil }
        func copyToClipboard(_ clip: Clip, thenPaste: Bool) {}
        func newClip() -> Clip? { nil }
    }

    /// Draws every screen to a PNG, in light and dark, from windows that are never shown.
    /// The file names are compared against a baseline, so they must not change.
    static func snapshot(to folder: URL) async {
        let textClips = [
            Clip(.text("git@github.com:acme/hunch.git"), app: "Safari"), Clip(.text("sam@example.com"), app: "Mail"),
            Clip(.text("const total = items.reduce((sum, item) => sum + item.price, 0)"), app: "Zed"),
            Clip(.text("ghp_abcdefghijklmnop1234"), app: "GitHub"), Clip(.text("14 Hill Road, Bandra West, Mumbai 400050"), app: "Notes"),
        ]
        let secretClip = textClips[3]
        let defaults = UserDefaults(suiteName: "hunch.snapshot")!
        func makeApp(
            hasPermissions: Bool = true, clips: [Clip] = [], pill: Pill? = nil, connection: Connection = .claude,
            status: ConnectionStatus = .ok, modelWasUnsure: Bool = true, hadNoScreenshot: Bool = false,
            modelFoundNoFit: Bool = false, canPaste: Bool? = nil, isLocked: Bool = false
        ) -> AppModel {
            let system = StaticSystem()
            system.hasPermissions = hasPermissions
            system.canPasteOverride = canPaste
            let app = AppModel(system: system, defaults: defaults)
            app.stageForSnapshot(
                clips: clips, pill: pill, connection: connection, connectionStatus: status, modelWasUnsure: modelWasUnsure,
                hadNoScreenshot: hadNoScreenshot, modelFoundNoFit: modelFoundNoFit)
            if isLocked {
                app.pretendLocked = true
                app.checkLock()
            }
            return app
        }
        let imageClips = [
            Clip(.image(png: labelledScreenshot("After"), width: 2560, height: 1640), app: "Shottr", date: .now.addingTimeInterval(-15)),
            Clip(.image(png: titledImage("Revenue", bars: true), width: 600, height: 400), app: "Google Chrome",
                 date: .now.addingTimeInterval(-90)),
            Clip(.image(png: titledImage("Lunch", bars: false), width: 600, height: 400), app: "Preview",
                 date: .now.addingTimeInterval(-4000)),
        ]
        let longClip = Clip(
            .text("https://www.example.com/a/very/long/path/that/keeps/going/and/going/until/it/cannot/fit?query=1&more=2"),
            app: "Google Chrome Canary")
        let manyClips = (0..<14).map { Clip(.text("Copied line number \($0) with a little more text"), app: "Notes") }
        for isDark in [true, false] {
            let appearanceName = isDark ? "dark" : "light"
            func shoot(_ name: String, _ view: some View) async {
                let host = NSHostingView(rootView: view)
                let window = NSWindow(
                    contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered,
                    defer: false)
                window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                window.backgroundColor = isDark ? NSColor(white: 0.25, alpha: 1) : NSColor(white: 0.9, alpha: 1)
                window.contentView = host
                try? await Task.sleep(for: .milliseconds(350))
                host.layoutSubtreeIfNeeded()
                guard let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * 2), pixelsHigh: Int(host.bounds.height * 2),
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: 0, bitsPerPixel: 0) else { return }
                bitmap.size = host.bounds.size
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let file = folder.appending(path: "\(name)-\(appearanceName).png")
                try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
            }
            func shootPill(
                _ name: String, _ pill: Pill, modelWasUnsure: Bool = true, hadNoScreenshot: Bool = false,
                modelFoundNoFit: Bool = false
            ) async {
                let app = makeApp(
                    pill: pill, modelWasUnsure: modelWasUnsure, hadNoScreenshot: hadNoScreenshot, modelFoundNoFit: modelFoundNoFit)
                let backdrop = isDark ? Color(white: 0.25) : Color(white: 0.92)
                await shoot("pill-\(name)", PillView(app: app, usesPlainBackground: true).background(backdrop))
            }

            // Setup
            await shoot("s0-none", SetupView(app: makeApp(hasPermissions: false), finish: {}))
            await shoot("s0-half", SetupView(app: makeApp(hasPermissions: false, canPaste: true), finish: {}))
            await shoot("s0-done", SetupView(app: makeApp(), finish: {}))
            await shoot("s1-ok", SetupView(app: makeApp(), finish: {}, step: .connect))
            await shoot("s1-checking", SetupView(app: makeApp(status: .checking), finish: {}, step: .connect))
            await shoot("s1-unknown", SetupView(app: makeApp(status: .unknown), finish: {}, step: .connect))
            await shoot(
                "s1-signedout", SetupView(app: makeApp(status: .failed(.signedOut("Claude Code"))), finish: {}, step: .connect))
            await shoot(
                "s1-limit", SetupView(app: makeApp(connection: .codex, status: .failed(.usageLimit)), finish: {}, step: .connect))
            await shoot(
                "s1-key", SetupView(app: makeApp(connection: .anthropic, status: .failed(.noKey)), finish: {}, step: .connect))
            Connection.pretendMissing = [.claude, .codex]
            await shoot(
                "s1-missing",
                SetupView(app: makeApp(status: .failed(.toolNotInstalled("Claude Code"))), finish: {}, step: .connect))
            Connection.pretendMissing = []
            await shoot("s2-none", SetupView(app: makeApp(), finish: {}, step: .copy))
            await shoot("s2-some", SetupView(app: makeApp(), finish: {}, step: .copy, copiedSampleIndices: [0, 2]))
            await shoot("s2-all", SetupView(app: makeApp(), finish: {}, step: .copy, copiedSampleIndices: [0, 1, 2]))
            await shoot("s3-empty", SetupView(app: makeApp(), finish: {}, step: .paste))
            await shoot(
                "s0-alone",
                SetupView(app: makeApp(hasPermissions: false, canPaste: true), finish: {}, showsOnlyPermissions: true))
            await shoot("s3-wrongkey", SetupView(app: makeApp(), finish: {}, step: .paste, pressedCommandV: true))
            await shoot(
                "s4-keys-tried", KeysView(app: makeApp(), triedRows: [0]).padding(40).frame(width: 440).background(Color.paper))
            await shoot(
                "s4-keys-both", KeysView(app: makeApp(), triedRows: [0, 1]).padding(40).frame(width: 440).background(Color.paper))
            await shoot("s4-keys", SetupView(app: makeApp(), finish: {}, step: .keys))
            await shoot(
                "s3-filled",
                SetupView(
                    app: makeApp(), finish: {}, step: .paste,
                    practiceTexts: [SetupView.samples[0].text, SetupView.samples[1].text, ""]))

            // Settings
            await shoot("set-claude", SettingsView(app: makeApp()))
            let appWithPatterns = makeApp()
            _ = appWithPatterns.addPattern(#"^ORD-\d+"#)
            _ = appWithPatterns.addPattern(#"(?i)internal[- ]id"#)
            await shoot(
                "set-patterns",
                SettingsView(app: appWithPatterns, patternDraft: "(", patternProblem: "That isn't a valid pattern"))
            // The patterns are saved in defaults that the screens below share: take them out again.
            appWithPatterns.patterns.forEach(appWithPatterns.removePattern)
            await shoot("set-codex", SettingsView(app: makeApp(connection: .codex)))
            await shoot(
                "set-choosing",
                VStack { ConnectView(app: makeApp(), compact: true, isChoosing: true) }
                    .padding(28).frame(width: 460).background(Color.paper))
            await shoot("set-openai", SettingsView(app: makeApp(connection: .openai)))
            await shoot("set-gemini-nokey", SettingsView(app: makeApp(connection: .gemini, status: .failed(.noKey))))
            await shoot(
                "recorder",
                VStack {
                    ShortcutRecorder(app: makeApp(), isForImages: false, isListening: true)
                    ShortcutRecorder(app: makeApp(), isForImages: true)
                }
                .padding().background(Color.paper))
            await shoot("set-failed", SettingsView(app: makeApp(status: .failed(.signedOut("Claude Code")))))
            await shoot("set-offline", SettingsView(app: makeApp(status: .failed(.offline))))

            // Menu
            await shoot("menu-full", RecentView(app: makeApp(clips: imageClips + textClips)) { _ in })
            await shoot("menu-asking", RecentView(app: makeApp(clips: textClips), open: { _ in }, isConfirmingForget: true))
            await shoot(
                "set-badmodel", SettingsView(app: makeApp(connection: .codex, status: .failed(.modelUnavailable("Codex")))))
            let longToolError = ConnectionError.tidy("ERROR: The 'gpt-6.3-astra' model is not supported when using Codex with a ChatGPT account. Please pick another model from the list and try again later on.")
            await shoot("set-other", SettingsView(app: makeApp(connection: .codex, status: .failed(.other(longToolError)))))
            await shoot("set-locked", SettingsView(app: makeApp(isLocked: true)))
            await shoot("menu-many", RecentView(app: makeApp(clips: [longClip] + manyClips)) { _ in })
            await shoot("menu-empty", RecentView(app: makeApp()) { _ in })
            await shoot("menu-noperm", RecentView(app: makeApp(hasPermissions: false)) { _ in })
            await shoot("menu-nolink", RecentView(app: makeApp(clips: textClips, status: .failed(.badKey))) { _ in })

            // The pill
            await shootPill("looking", .looking)
            await shootPill("pasted", .pasted(textClips[1].title, others: []))
            await shootPill("pasted-others", .pasted(textClips[1].title, others: [textClips[0]]))
            await shootPill("pasted-long", .pasted(longClip.title, others: [textClips[0]]))
            await shootPill("pasted-image", .pasted(imageClips[0].title, others: []))
            await shootPill("pick1", .pick([secretClip]))
            await shoot(
                "row-secret",
                VStack {
                    ClipRow(clip: secretClip, isHighlighted: false, trailing: { EmptyView() })
                    ClipRow(clip: secretClip, isHighlighted: true, trailing: { EmptyView() })
                }
                .frame(width: 380).padding(8).background(Color.paper))
            await shootPill("pick3", .pick([longClip, textClips[1], textClips[2]]))
            await shootPill("pick-another", .pick([textClips[0], textClips[4]]), modelWasUnsure: false)
            await shootPill("pick-nofit", .pick(Array(textClips.prefix(3))), modelFoundNoFit: true)
            await shootPill("pick-images", .pick(imageClips))
            await shootPill("pick-blind", .pick(Array(imageClips.prefix(2))), hadNoScreenshot: true)
            await shootPill("note-none", .note("Nothing copied yet", symbol: "doc.on.clipboard"))
            await shootPill("note-nofit", .note("Nothing you copied fits here", symbol: "circle.slash"))
            await shootPill("note-copied", .note("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard"))
            let errors: [ConnectionError] = [
                .signedOut("Claude Code"), .usageLimit, .offline, .noKey, .badKey, .noCredit, .busy, .timedOut,
                .toolNotInstalled("Codex"),
            ]
            for (index, error) in errors.enumerated() {
                let pill: Pill = error.needsSetup
                    ? .needsSetup(error.message)
                    : .note(error.message, symbol: error == .offline ? "wifi.slash" : "exclamationmark.triangle")
                await shootPill("trouble\(index)", pill)
            }
            await shootPill("allow-ax", .needsPermission(.accessibility))
            await shootPill("allow-screen", .needsPermission(.screen))
        }
        try? await icon.write(to: folder.appending(path: "icon.png"))
    }

    /// The app icon at 1024 px. `HUNCH_ICON` picks one of the other colourings, for comparing them.
    static var icon: Data {
        get async {
            let requestedIndex = ProcessInfo.processInfo.environment["HUNCH_ICON"].flatMap(Int.init) ?? Icon.shippedPaletteIndex
            return await Icon.png(Icon.palettes[min(max(requestedIndex, 0), Icon.palettes.count - 1)])
        }
    }
}

/// The letter H drawn as two I-beam text cursors, each with its little bars top and bottom, joined by a crossbar.
nonisolated struct CursorH: Shape {
    /// Set to a line width to get the filled outline of the strokes as one seamless shape.
    var solid: CGFloat?

    func path(in rect: CGRect) -> Path {
        guard let solid else { return lines(in: rect) }
        let inset = rect.insetBy(dx: solid / 2, dy: solid / 2)
        return Path(lines(in: inset).strokedPath(StrokeStyle(lineWidth: solid, lineCap: .round, lineJoin: .round)).cgPath.normalized(using: .winding))
    }

    private func lines(in rect: CGRect) -> Path {
        let serif = rect.width * 0.17
        var path = Path()
        for x in [rect.minX + serif, rect.maxX - serif] {
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            for y in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: x - serif, y: y))
                path.addLine(to: CGPoint(x: x + serif, y: y))
            }
        }
        path.move(to: CGPoint(x: rect.minX + serif, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - serif, y: rect.midY))
        return path
    }
}

/// A four-pointed spark with pinched sides.
nonisolated struct Spark: Shape {
    func path(in rect: CGRect) -> Path {
        let (c, r) = (CGPoint(x: rect.midX, y: rect.midY), min(rect.width, rect.height) / 2)
        let tips = [CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x + r, y: c.y), CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x - r, y: c.y)]
        var path = Path()
        path.move(to: tips[3])
        // Each side bows in toward the middle, which is what makes it a spark and not a diamond.
        for tip in tips { path.addQuadCurve(to: tip, control: CGPoint(x: c.x + (path.currentPoint!.x + tip.x - 2 * c.x) * 0.08, y: c.y + (path.currentPoint!.y + tip.y - 2 * c.y) * 0.08)) }
        path.closeSubpath()
        return path
    }
}
