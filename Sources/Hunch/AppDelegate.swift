import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let app = Hunch(desk: MacDesk())
    private lazy var panel = PillPanel(app: app)
    private lazy var recent = RecentPanel()
    private var item: NSStatusItem?
    private var windows: [String: NSWindow] = [:]
    private var summon: HotKey?
    private var summonImage: HotKey?
    private var borrowed: [HotKey] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon
        item.button?.action = #selector(toggleRecent)
        item.button?.target = self
        self.item = item

        app.brain.warm()
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [app] _ in
            MainActor.assumeIsolated { app.watchClipboard(); app.checkPermissions() }
        }.tolerance = 0.1
        follow({ [app] in [app.shortcut.name, app.imageShortcut.name, String(app.recording)] }) { [weak self] _ in self?.listen() }
        follow({ [app] in app.pill }) { [weak self] in self?.pillChanged($0) }
        app.openSettings = { [weak self] in self?.showSettings() }
        app.holdFront = { [weak self] in self?.holdFront() }
        app.offerModels()
        // Keep the model list in step with the provider: ask again each time Hunch comes to the front (opening
        // Settings does that), so a model added or dropped in Codex shows up without a restart.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [app] _ in
            MainActor.assumeIsolated { app.offerModels() }
        }
        // Opening the app by hand should show something. Starting with the Mac at login should stay out of the way.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if needsSetup || !atLogin { showFront() }
    }

    func applicationWillTerminate(_ notification: Notification) { app.brain.stop() }

    /// Opening the app again is how people look for a menu bar app: show them something.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showFront()
        return false
    }

    private var needsSetup: Bool { !app.ready || !UserDefaults.standard.bool(forKey: "setUp") }

    /// Runs `act` now and after every change.
    private func follow<T>(_ read: @escaping @MainActor () -> T, _ act: @escaping @MainActor (T) -> Void) {
        act(withObservationTracking(read) { [weak self] in
            Task { @MainActor in self?.follow(read, act) }
        })
    }

    private func listen() {
        summon?.release()
        summonImage?.release()
        (summon, summonImage) = (nil, nil)
        guard !app.recording else { return }
        summon = HotKey(app.shortcut.key, app.shortcut.modifiers) { [app] in app.summon() }
        summonImage = HotKey(app.imageShortcut.key, app.imageShortcut.modifiers) { [app] in app.summon(images: true) }
        let taken = (summon == nil, summonImage == nil)
        if taken != app.taken { app.taken = taken }
    }

    private func pillChanged(_ pill: Pill?) {
        // Escape, Return, arrows and 1-3 belong to Hunch only while the pill is asking for them.
        borrowed.forEach { $0.release() }
        borrowed = []
        var clickable = false
        switch pill {
        case .looking: borrow(kVK_Escape) { $0.dismiss() }
        case .pick(let clips):
            clickable = true
            borrow(kVK_Escape) { $0.dismiss() }
            borrow(kVK_Return) { $0.choose($0.selected) }
            borrow(kVK_DownArrow) { $0.move(1) }
            borrow(kVK_UpArrow) { $0.move(-1) }
            for (index, key) in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3].prefix(clips.count).enumerated() { borrow(key) { $0.choose(index) } }
        case .allow:
            clickable = true
            borrow(kVK_Escape) { $0.dismiss() }
            borrow(kVK_Return) { $0.grant() }
        case .fix:
            clickable = true
            borrow(kVK_Escape) { $0.dismiss() }
            borrow(kVK_Return) { $0.fix() }
        case .pasted, .note, nil: break
        }
        panel.ignoresMouseEvents = !clickable
        // A click anywhere else closes the bubble. Clicks on the bubble itself never reach this.
        if pill != nil, outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [app] _ in
                Task { @MainActor in app.dismiss() }
            }
        } else if pill == nil, let watching = outside {
            NSEvent.removeMonitor(watching)
            outside = nil
        }
        if pill != nil {
            if !panel.isVisible || pill == .looking { panel.place(at: app.anchor) }
            panel.orderFrontRegardless()
        } else {
            Task { [app, panel] in
                try? await Task.sleep(for: .milliseconds(220))  // let it fade
                if app.pill == nil { panel.orderOut(nil) }
            }
        }
    }

    private var outside: Any?

    private func borrow(_ key: Int, _ act: @escaping (Hunch) -> Void) {
        if let hotKey = HotKey(key, action: { [app] in act(app) }) { borrowed.append(hotKey) }
    }

    // MARK: Windows

    @objc private func toggleRecent() {
        guard let button = item?.button else { return }
        // A click on the icon while the list is open has already closed it: don't open it straight back up.
        if recent.isVisible || recent.closedAt.timeIntervalSinceNow > -0.25 { return recent.close() }
        let content = NSHostingController(rootView: RecentView(app: app) { [weak self] place in
            self?.recent.close()
            switch place {
            case .setup: self?.showFront()
            case .settings: self?.showSettings()
            case .quit: NSApp.terminate(nil)
            }
        })
        recent.show(content, under: button)
    }

    private func showSetup() {
        show("setup", title: "") { [weak self] in
            SetupView(app: self!.app, finish: {
                UserDefaults.standard.set(true, forKey: "setUp")
                self?.windows["setup"]?.close()
            }, resize: { height in self?.fit("setup", height: height) },
               step: self!.app.ready ? (self!.app.connected ? .copy : .connect) : .allow)
        }
    }

    /// After an update macOS can forget a permission. That needs one small screen, not the whole first run again.
    private func showAllow() {
        show("setup", title: "") { [weak self] in
            SetupView(app: self!.app, finish: { self?.windows["setup"]?.close() }, resize: { height in self?.fit("setup", height: height) }, alone: true)
        }
    }

    /// What to show someone who opens Hunch.
    private func showFront() {
        if !UserDefaults.standard.bool(forKey: "setUp") { showSetup() } else if !app.ready { showAllow() } else { showSettings() }
    }

    /// A system prompt (the Keychain password, say) hands the screen to whichever app was behind it when it closes,
    /// and macOS may turn down a single request to come forward. So float the window above the rest for a moment,
    /// and keep asking until Hunch is really the front app.
    private func holdFront() {
        let open = windows.values.filter(\.isVisible)
        guard !open.isEmpty else { return showSettings() }
        open.forEach { $0.level = .floating; $0.orderFrontRegardless() }
        Task {
            for _ in 0..<12 {
                if !NSApp.isActive {
                    NSApp.activate(ignoringOtherApps: true)
                    NSRunningApplication.current.activate(options: [.activateAllWindows])
                }
                open.forEach { $0.makeKeyAndOrderFront(nil) }
                try? await Task.sleep(for: .milliseconds(200))
            }
            open.forEach { $0.level = .normal }
        }
    }

    /// Makes a window exactly as tall as what's in it, keeping its top edge where it is.
    private var heights: [String: CGFloat] = [:]

    private func fit(_ name: String, height: CGFloat) {
        // The first screen reports its height while its window is still being made: keep it for when the window exists.
        heights[name] = height
        guard let window = windows[name] else { return }
        var frame = window.frame
        // When the content runs under the title bar, the window is exactly as tall as the content: adding the bar's height left a gap at the bottom.
        let tall = window.styleMask.contains(.fullSizeContentView) ? height : window.frameRect(forContentRect: CGRect(x: 0, y: 0, width: frame.width, height: height)).height
        guard abs(tall - frame.height) > 0.5 else { return }
        frame.origin.y += frame.height - tall
        frame.size.height = tall
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private func showSettings() { show("settings", title: "Hunch") { [app] in SettingsView(app: app) } }

    private func show(_ name: String, title: String, _ view: () -> some View) {
        if windows[name] == nil {
            let host = NSHostingController(rootView: view())
            if name != "settings" {
                // The content already runs under the title bar. Left alone, the host adds the bar's height again
                // and forces the window that much taller than its content.
                host.sizingOptions = []
                host.safeAreaRegions = []
            }
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            if name == "settings" { window.styleMask.remove(.fullSizeContentView) }
            window.title = title
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(Color.paper)
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.identifier = .init(name)
            window.delegate = self
            window.center()
            windows[name] = window
            // With the host no longer sizing the window, give it its width here; the content reports its own height.
            if name != "settings" { window.setFrame(CGRect(x: 0, y: 0, width: 440, height: heights[name] ?? 300), display: false) }
            if let height = heights[name] { fit(name, height: height) }
            window.center()
        }
        // A menu bar app isn't frontmost when asked to show a window: insist, or it opens behind everything.
        NSApp.activate(ignoringOtherApps: true)
        windows[name]?.makeKeyAndOrderFront(nil)
        windows[name]?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let name = window.identifier?.rawValue else { return }
        window.contentViewController = nil
        windows[name] = nil
    }

    // MARK: Bits

    /// Never seen, but without it ⌘V does nothing in our own fields.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let file = NSMenu(title: "Hunch")
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        file.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let main = NSMenu()
        for menu in [file, edit] { main.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu }
        return main
    }

    /// A text cursor caught blinking, as in the app icon: there, fading, nearly gone, and the outline where it was.
    static let menuBarIcon: NSImage = {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { _ in
            for (slot, strength) in [1.0, 0.55, 0.3].enumerated() {
                NSColor.black.withAlphaComponent(strength).setFill()
                NSBezierPath(roundedRect: CGRect(x: 1.5 + Double(slot) * 4.2, y: 3, width: 2.4, height: 12), xRadius: 1.2, yRadius: 1.2).fill()
            }
            let ghost = NSBezierPath(roundedRect: CGRect(x: 14.4, y: 3.3, width: 1.9, height: 11.4), xRadius: 0.95, yRadius: 0.95)
            ghost.lineWidth = 0.7
            ghost.setLineDash([1.6, 1.4], count: 2, phase: 0)
            NSColor.black.withAlphaComponent(0.6).setStroke()
            ghost.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Hunch"
        return image
    }()
}

/// The menu bar list: a plain rounded panel that hangs under the icon, like a menu, with no arrow.
/// It closes when you click anywhere else or press Escape.
final class RecentPanel: NSPanel {
    private(set) var closedAt = Date.distantPast
    private var outside: Any?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        (isOpaque, backgroundColor, hasShadow, level) = (false, .clear, true, .popUpMenu)
        (isReleasedWhenClosed, hidesOnDeactivate) = (false, false)
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }

    func show(_ content: NSViewController, under button: NSStatusBarButton) {
        guard let anchor = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) else { return }
        contentViewController = content
        let view = content.view
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 0.5
        view.layer?.borderColor = NSColor.separatorColor.cgColor
        let size = view.fittingSize
        let screen = (button.window?.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        // Centred under the icon, kept on the screen.
        let x = min(max(anchor.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        setFrame(NSRect(x: x, y: anchor.minY - 6 - size.height, width: size.width, height: size.height), display: true)
        makeKeyAndOrderFront(nil)
        invalidateShadow()
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    override func resignKey() {
        super.resignKey()
        close()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        if isVisible { closedAt = Date() }
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        super.close()
    }
}
