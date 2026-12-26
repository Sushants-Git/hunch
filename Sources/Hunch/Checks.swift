import AppKit
import HunchCore
import SwiftUI

/// Ways to check the app without touching the user's clipboard, screen or focus.
enum Checks {
    /// A pretend Mac for the self-test: an email field, and one more copy made mid-thought.
    private final class FakeDesk: Desk {
        var copies = ["late copy", "sam@example.com", "14 Hill Road, Mumbai", "https://example.com/invite"]
        var pasted: [Clip] = []
        let frontPID: pid_t = 1
        let canPaste = true, canLook = true
        func place() -> Place { Place(pid: 1, app: "Safari", focus: focus) }
        func picture(of place: Place) async -> Data? { nil }
        var focus = "window: Your profile\nfield role: text field\nfield title: Email address"
        func put(_ clip: Clip, press: Bool) { if press { pasted.append(clip) } }
        func newClip() -> Clip? { copies.popLast().map { Clip(.text($0), app: "Mail") } }
    }

    /// The real app logic and the real model, end to end.
    static func selfTest() async -> Bool {
        let desk = FakeDesk()
        let app = Hunch(desk: desk, defaults: UserDefaults(suiteName: "hunch.selftest")!)
        app.brain.warm()
        defer { app.brain.stop() }
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<2 { app.watchClipboard() }
        let start = ContinuousClock.now
        app.summon()  // takes in the third copy itself
        guard app.pill == .looking else { print("FAIL: no pill"); return false }
        app.watchClipboard()  // the late one
        while app.pill == .looking { try? await Task.sleep(for: .milliseconds(10)) }
        let took = ContinuousClock.now - start
        let ended = app.pill
        // The model may be unsure with no picture to go on. Then the right clip must be first in the list.
        if case .pick = ended { app.choose(0) }
        let right = desk.pasted.map(\.title) == ["sam@example.com"] && app.history.clips.first?.title == "late copy"
        try? await Task.sleep(for: .seconds(3))
        let gone = app.pill == nil

        // Escape while it's thinking: nothing may be pasted afterwards.
        app.summon()
        try? await Task.sleep(for: .milliseconds(150))
        app.dismiss()
        try? await Task.sleep(for: .seconds(3))
        let cancelled = app.pill == nil && desk.pasted.count == 1
        // The image key: two copied images, one of which is what the conversation asks for.
        desk.focus = "window: Slack, #finance\nfield role: text field\nplaceholder: Reply to Priya: can you send me the revenue chart?"
        app.copy(Clip(.image(png: sign("Lunch menu", bars: false), width: 600, height: 400), app: "Preview"))
        app.copy(Clip(.image(png: sign("Revenue by quarter", bars: true), width: 600, height: 400), app: "Numbers"))
        app.copy(Clip(.image(png: sign("Office seating plan", bars: false), width: 600, height: 400), app: "Preview"))
        app.summon(images: true)
        while app.pill == .looking { try? await Task.sleep(for: .milliseconds(10)) }
        if case .pick = app.pill { app.choose(0) }
        let image = desk.pasted.last?.app == "Numbers"
        print("image key: \(image ? "PASS" : "FAIL"), pasted the image from \(desk.pasted.last?.app ?? "nowhere"); ended on \(String(describing: app.pill).prefix(60))")
        guard image else { return false }

        // "The after one": two steps of the same flow, told apart by what they show and when they were copied.
        desk.focus = "window: Slack, #design\nfield role: text field\ntyped so far: Hey i need the after ss of the flow"
        app.forget()
        app.copy(Clip(.image(png: sign("Checkout: enter card", bars: false), width: 600, height: 400), app: "Chrome", date: .now.addingTimeInterval(-300)))
        app.copy(Clip(.image(png: sign("Checkout: enter card", bars: true), width: 600, height: 400), app: "Chrome", date: .now.addingTimeInterval(-20)))
        app.summon(images: true)
        while app.pill == .looking { try? await Task.sleep(for: .milliseconds(10)) }
        let decided = if case .pasted = app.pill { true } else { false }
        let after = decided && desk.pasted.last?.date ?? .distantPast > .now.addingTimeInterval(-100)
        print("after one: \(after ? "PASS" : "FAIL"); ended on \(String(describing: app.pill).prefix(50))")
        guard after else { return false }

        // The label is written in the screenshots themselves, small, and the newest copy is not the answer.
        desk.focus = "window: Notes\nfield role: text entry area\ntyped so far: After ss"
        app.forget()
        for (label, age) in [("Before", 36.0), ("After", 34), ("Mobile", 30)] {
            app.copy(Clip(.image(png: screenshot(label), width: 2560, height: 1640), app: label, date: .now.addingTimeInterval(-age)))
        }
        let began = ContinuousClock.now
        app.summon(images: true)
        while app.pill == .looking { try? await Task.sleep(for: .milliseconds(10)) }
        let read = { if case .pasted = app.pill { true } else { false } }() && desk.pasted.last?.app == "After"
        print("label in image: \(read ? "PASS" : "FAIL") in \(ContinuousClock.now - began); ended on \(String(describing: app.pill).prefix(40)); pasted \(desk.pasted.last?.app ?? "")")
        guard read else { return false }
        print("\(right && gone && cancelled ? "PASS" : "FAIL"): pasted \(desk.pasted.map(\.title)) in \(took); pill left: \(gone); escape stops it: \(cancelled); ended on \(String(describing: ended).prefix(160))")
        return right && gone && cancelled
    }

    /// A plain picture with a title, and a bar chart if asked.
    /// A full-size screenshot of the same page, told apart only by a small label at the top.
    private static func screenshot(_ label: String) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2560, pixelsHigh: 1640, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(white: 0.1, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: 2560, height: 1640).fill()
        NSColor(white: 0.96, alpha: 1).setFill()
        CGRect(x: 60, y: 60, width: 2440, height: 1460).fill()
        label.draw(at: CGPoint(x: 1240, y: 1560), withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.white])
        "Join the hackathon".draw(at: CGPoint(x: 1100, y: 1100), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 36), .foregroundColor: NSColor.black])
        NSColor.systemGreen.setFill()
        CGRect(x: 1180, y: 780, width: 200, height: 240).fill()
        NSColor.systemBlue.setFill()
        CGRect(x: 1080, y: 660, width: 400, height: 70).fill()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }

    private static func sign(_ title: String, bars: Bool) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 600, height: 400).fill()
        title.draw(at: CGPoint(x: 40, y: 330), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34), .foregroundColor: NSColor.black])
        if bars {
            NSColor.systemBlue.setFill()
            for (index, height) in [90.0, 140, 120, 230].enumerated() { CGRect(x: 70 + Double(index) * 120, y: 50, width: 80, height: height).fill() }
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }

    /// Draws every screen to a PNG, in light and dark, from windows that are never shown.
    static func snapshot(to folder: URL) async {
        final class Still: Desk {
            var ready = true
            var paste: Bool?
            var frontPID: pid_t { 1 }
            var canPaste: Bool { paste ?? ready }
            var canLook: Bool { ready }
            func place() -> Place { Place() }
            func picture(of place: Place) async -> Data? { nil }
            func put(_ clip: Clip, press: Bool) {}
            func newClip() -> Clip? { nil }
        }
        let clips = [
            Clip(.text("git@github.com:acme/hunch.git"), app: "Safari"), Clip(.text("sam@example.com"), app: "Mail"),
            Clip(.text("const total = items.reduce((sum, item) => sum + item.price, 0)"), app: "Zed"),
            Clip(.text("ghp_abcdefghijklmnop1234"), app: "GitHub"), Clip(.text("14 Hill Road, Bandra West, Mumbai 400050"), app: "Notes"),
        ]
        let defaults = UserDefaults(suiteName: "hunch.snapshot")!
        func made(ready: Bool = true, clips: [Clip] = [], pill: Pill? = nil, connection: Connection = .claude, link: Status = .ok,
                  unsure: Bool = true, blind: Bool = false, stumped: Bool = false, paste: Bool? = nil, locked: Bool = false) -> Hunch {
            let desk = Still()
            desk.ready = ready
            desk.paste = paste
            let app = Hunch(desk: desk, defaults: defaults)
            app.stage(clips, pill, connection: connection, link: link, unsure: unsure, blind: blind, stumped: stumped)
            if locked { app.pretendLocked = true; app.checkLock() }
            return app
        }
        let shots = [Clip(.image(png: screenshot("After"), width: 2560, height: 1640), app: "Shottr", date: .now.addingTimeInterval(-15)),
                     Clip(.image(png: sign("Revenue", bars: true), width: 600, height: 400), app: "Google Chrome", date: .now.addingTimeInterval(-90)),
                     Clip(.image(png: sign("Lunch", bars: false), width: 600, height: 400), app: "Preview", date: .now.addingTimeInterval(-4000))]
        let long = Clip(.text("https://www.example.com/a/very/long/path/that/keeps/going/and/going/until/it/cannot/fit?query=1&more=2"), app: "Google Chrome Canary")
        let many = (0..<14).map { Clip(.text("Copied line number \($0) with a little more text"), app: "Notes") }
        for dark in [true, false] {
            let mode = dark ? "dark" : "light"
            func shoot(_ name: String, _ view: some View) async {
                let host = NSHostingView(rootView: view)
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.backgroundColor = dark ? NSColor(white: 0.25, alpha: 1) : NSColor(white: 0.9, alpha: 1)
                window.contentView = host
                try? await Task.sleep(for: .milliseconds(350))
                host.layoutSubtreeIfNeeded()
                guard let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * 2), pixelsHigh: Int(host.bounds.height * 2), bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                bitmap.size = host.bounds.size
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(mode).png"))
            }
            func pill(_ name: String, _ pill: Pill, unsure: Bool = true, blind: Bool = false, stumped: Bool = false) async {
                await shoot("pill-\(name)", PillView(app: made(pill: pill, unsure: unsure, blind: blind, stumped: stumped), plain: true).background(dark ? Color(white: 0.25) : Color(white: 0.92)))
            }
            // Setup
            await shoot("s0-none", SetupView(app: made(ready: false), finish: {}))
            await shoot("s0-half", SetupView(app: made(ready: false, paste: true), finish: {}))
            await shoot("s0-done", SetupView(app: made(), finish: {}))
            await shoot("s1-ok", SetupView(app: made(), finish: {}, step: .connect))
            await shoot("s1-checking", SetupView(app: made(link: .checking), finish: {}, step: .connect))
            await shoot("s1-unknown", SetupView(app: made(link: .unknown), finish: {}, step: .connect))
            await shoot("s1-signedout", SetupView(app: made(link: .failed(.signedOut("Claude Code"))), finish: {}, step: .connect))
            await shoot("s1-limit", SetupView(app: made(connection: .codex, link: .failed(.limit)), finish: {}, step: .connect))
            await shoot("s1-key", SetupView(app: made(connection: .key, link: .failed(.noKey)), finish: {}, step: .connect))
            Connection.pretendMissing = [.claude, .codex]
            await shoot("s1-missing", SetupView(app: made(link: .failed(.missing("Claude Code"))), finish: {}, step: .connect))
            Connection.pretendMissing = []
            await shoot("s2-none", SetupView(app: made(), finish: {}, step: .copy))
            await shoot("s2-some", SetupView(app: made(), finish: {}, step: .copy, copied: [0, 2]))
            await shoot("s2-all", SetupView(app: made(), finish: {}, step: .copy, copied: [0, 1, 2]))
            await shoot("s3-empty", SetupView(app: made(), finish: {}, step: .paste))
            await shoot("s0-alone", SetupView(app: made(ready: false, paste: true), finish: {}, alone: true))
            await shoot("s3-wrongkey", SetupView(app: made(), finish: {}, step: .paste, wrongKey: true))
            await shoot("s4-keys-tried", KeysView(app: made(), tried: [0]).padding(40).frame(width: 440).background(Color.paper))
            await shoot("s4-keys-both", KeysView(app: made(), tried: [0, 1]).padding(40).frame(width: 440).background(Color.paper))
            await shoot("s4-keys", SetupView(app: made(), finish: {}, step: .keys))
            await shoot("s3-filled", SetupView(app: made(), finish: {}, step: .paste, typed: [SetupView.samples[0].text, SetupView.samples[1].text, ""]))
            // Settings
            await shoot("set-claude", SettingsView(app: made()))
            let fussy = made(); _ = fussy.addPattern(#"^ORD-\d+"#); _ = fussy.addPattern(#"(?i)internal[- ]id"#)
            await shoot("set-patterns", SettingsView(app: fussy, draft: "(", complaint: "That isn't a valid pattern"))
            fussy.patterns.forEach(fussy.removePattern)   // these defaults are shared with the screens below
            await shoot("set-codex", SettingsView(app: made(connection: .codex)))
            await shoot("set-choosing", VStack { ConnectView(app: made(), compact: true, choosing: true) }.padding(28).frame(width: 460).background(Color.paper))
            await shoot("set-openai", SettingsView(app: made(connection: .openai)))
            await shoot("set-gemini-nokey", SettingsView(app: made(connection: .gemini, link: .failed(.noKey))))
            await shoot("recorder", VStack { ShortcutRecorder(app: made(), image: false, listening: true); ShortcutRecorder(app: made(), image: true) }.padding().background(Color.paper))
            await shoot("set-failed", SettingsView(app: made(link: .failed(.signedOut("Claude Code")))))
            await shoot("set-offline", SettingsView(app: made(link: .failed(.offline))))
            // Menu
            await shoot("menu-full", RecentView(app: made(clips: shots + clips)) { _ in })
            await shoot("menu-asking", RecentView(app: made(clips: clips), open: { _ in }, asking: true))
            await shoot("set-badmodel", SettingsView(app: made(connection: .codex, link: .failed(.badModel("Codex")))))
            await shoot("set-other", SettingsView(app: made(connection: .codex, link: .failed(.other(Trouble.tidy("ERROR: The 'gpt-6.3-astra' model is not supported when using Codex with a ChatGPT account. Please pick another model from the list and try again later on."))))))
            await shoot("set-locked", SettingsView(app: made(locked: true)))
            await shoot("menu-many", RecentView(app: made(clips: [long] + many)) { _ in })
            await shoot("menu-empty", RecentView(app: made()) { _ in })
            await shoot("menu-noperm", RecentView(app: made(ready: false)) { _ in })
            await shoot("menu-nolink", RecentView(app: made(clips: clips, link: .failed(.badKey))) { _ in })
            // The bubble
            await pill("looking", .looking)
            await pill("pasted", .pasted(clips[1].title, others: []))
            await pill("pasted-others", .pasted(clips[1].title, others: [clips[0]]))
            await pill("pasted-long", .pasted(long.title, others: [clips[0]]))
            await pill("pasted-image", .pasted(shots[0].title, others: []))
            await pill("pick1", .pick([clips[3]]))
            await shoot("row-secret", VStack { ClipRow(clip: clips[3], lit: false, trailing: { EmptyView() }, explaining: true); ClipRow(clip: clips[3], lit: true, trailing: { EmptyView() }) }.frame(width: 380).padding(8).background(Color.paper))
            await pill("pick3", .pick([long, clips[1], clips[2]]))
            await pill("pick-another", .pick([clips[0], clips[4]]), unsure: false)
            await pill("pick-nofit", .pick(Array(clips.prefix(3))), stumped: true)
            await pill("pick-images", .pick(shots))
            await pill("pick-blind", .pick(Array(shots.prefix(2))), blind: true)
            await pill("note-none", .note("Nothing copied yet", symbol: "doc.on.clipboard"))
            await pill("note-nofit", .note("Nothing you copied fits here", symbol: "circle.slash"))
            await pill("note-copied", .note("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard"))
            for (index, trouble) in [Trouble.signedOut("Claude Code"), .limit, .offline, .noKey, .badKey, .noCredit, .busy, .tooLong, .missing("Codex")].enumerated() {
                await pill("trouble\(index)", trouble.needsSetup ? .fix(trouble.message) : .note(trouble.message, symbol: trouble == .offline ? "wifi.slash" : "exclamationmark.triangle"))
            }
            await pill("allow-ax", .allow(.accessibility))
            await pill("allow-screen", .allow(.screen))
        }
        try? await icon.write(to: folder.appending(path: "icon.png"))
    }

    /// The app icon at 1024 px. `HUNCH_ICON` picks one of the other looks, for comparing them.
    static var icon: Data {
        get async {
            let pick = ProcessInfo.processInfo.environment["HUNCH_ICON"].flatMap(Int.init) ?? Icon.chosen
            return await Icon.png(Icon.looks[min(max(pick, 0), Icon.looks.count - 1)])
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
