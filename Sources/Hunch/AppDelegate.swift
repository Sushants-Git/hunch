import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let app = AppModel(system: MacSystem())
    private lazy var pillPanel = PillPanel(app: app)
    private lazy var recentPanel = RecentPanel()
    private var statusItem: NSStatusItem?
    private var windows: [String: NSWindow] = [:]
    private var contentHeights: [String: CGFloat] = [:]
    private var textHotKey: HotKey?
    private var imageHotKey: HotKey?
    /// Escape, Return, arrows and 1 to 3, held only while the pill is showing.
    private var pillHotKeys: [HotKey] = []
    private var outsideClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.menuBarIcon
        statusItem.button?.action = #selector(toggleRecentPanel)
        statusItem.button?.target = self
        self.statusItem = statusItem

        app.modelClient.warmUp()
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [app] _ in
            MainActor.assumeIsolated {
                app.recordNewClip()
                app.checkPermissions()
            }
        }.tolerance = 0.1
        observe { [app] in
            [app.textShortcut.name, app.imageShortcut.name, String(app.isRecordingShortcut)]
        } onChange: { [weak self] _ in
            self?.registerShortcuts()
        }
        observe { [app] in app.pill } onChange: { [weak self] in self?.pillDidChange($0) }
        app.openSettings = { [weak self] in self?.showSettings() }
        app.keepWindowsInFront = { [weak self] in self?.keepWindowsInFront() }
        app.refreshModels()
        // Keep the model list in step with the provider: ask again each time Hunch comes to the front (opening
        // Settings does that), so a model added or dropped in Codex shows up without a restart.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [app] _ in
            MainActor.assumeIsolated { app.refreshModels() }
        }
        // Opening the app by hand should show something. Starting with the Mac at login should stay out of the way.
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let wasLaunchedAtLogin = launchEvent?.eventID == kAEOpenApplication
            && launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if needsSetup || !wasLaunchedAtLogin { showMainWindow() }
    }

    func applicationWillTerminate(_ notification: Notification) { app.modelClient.stop() }

    /// Opening the app again is how people look for a menu bar app: show them something.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return false
    }

    private var hasFinishedSetup: Bool { UserDefaults.standard.bool(forKey: "setUp") }
    private var needsSetup: Bool { !app.hasPermissions || !hasFinishedSetup }

    /// Calls `onChange` with the value now, and again after every change to the observable state `read` uses.
    private func observe<Value>(_ read: @escaping @MainActor () -> Value, onChange: @escaping @MainActor (Value) -> Void) {
        onChange(withObservationTracking(read) { [weak self] in
            Task { @MainActor in self?.observe(read, onChange: onChange) }
        })
    }

    // MARK: Hotkeys

    private func registerShortcuts() {
        textHotKey?.release()
        imageHotKey?.release()
        textHotKey = nil
        imageHotKey = nil
        guard !app.isRecordingShortcut else { return }
        textHotKey = HotKey(app.textShortcut.key, app.textShortcut.modifiers) { [app] in app.startGuess() }
        imageHotKey = HotKey(app.imageShortcut.key, app.imageShortcut.modifiers) { [app] in app.startGuess(images: true) }
        let unavailable = (textHotKey == nil, imageHotKey == nil)
        if unavailable != app.unavailableShortcuts { app.unavailableShortcuts = unavailable }
    }

    private func registerPillHotKey(_ key: Int, _ action: @escaping (AppModel) -> Void) {
        if let hotKey = HotKey(key, action: { [app] in action(app) }) { pillHotKeys.append(hotKey) }
    }

    private func pillDidChange(_ pill: Pill?) {
        pillHotKeys.forEach { $0.release() }
        pillHotKeys = []
        var isClickable = false
        switch pill {
        case .looking:
            registerPillHotKey(kVK_Escape) { $0.dismiss() }
        case .pick(let clips):
            isClickable = true
            registerPillHotKey(kVK_Escape) { $0.dismiss() }
            registerPillHotKey(kVK_Return) { $0.choose($0.selectedIndex) }
            registerPillHotKey(kVK_DownArrow) { $0.moveSelection(by: 1) }
            registerPillHotKey(kVK_UpArrow) { $0.moveSelection(by: -1) }
            for (index, key) in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3].prefix(clips.count).enumerated() {
                registerPillHotKey(key) { $0.choose(index) }
            }
        case .needsPermission:
            isClickable = true
            registerPillHotKey(kVK_Escape) { $0.dismiss() }
            registerPillHotKey(kVK_Return) { $0.grantMissingPermission() }
        case .needsSetup:
            isClickable = true
            registerPillHotKey(kVK_Escape) { $0.dismiss() }
            registerPillHotKey(kVK_Return) { $0.openSettingsFromPill() }
        case .pasted, .note, nil:
            break
        }
        pillPanel.ignoresMouseEvents = !isClickable
        // A click anywhere else closes the pill. Clicks on the pill itself never reach a global monitor.
        if pill != nil, outsideClickMonitor == nil {
            let mouseDowns: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDowns) { [app] _ in
                Task { @MainActor in app.dismiss() }
            }
        } else if pill == nil, let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if pill != nil {
            if !pillPanel.isVisible || pill == .looking { pillPanel.place(at: app.pillAnchor) }
            pillPanel.orderFrontRegardless()
        } else {
            Task { [app, pillPanel] in
                // Let it fade out first.
                try? await Task.sleep(for: .milliseconds(220))
                if app.pill == nil { pillPanel.orderOut(nil) }
            }
        }
    }

    // MARK: Windows

    @objc private func toggleRecentPanel() {
        guard let button = statusItem?.button else { return }
        // A click on the icon while the list is open has already closed it: don't open it straight back up.
        if recentPanel.isVisible || recentPanel.closedDate.timeIntervalSinceNow > -0.25 { return recentPanel.close() }
        let content = NSHostingController(rootView: RecentView(app: app) { [weak self] destination in
            self?.recentPanel.close()
            switch destination {
            case .setup: self?.showMainWindow()
            case .settings: self?.showSettings()
            case .quit: NSApp.terminate(nil)
            }
        })
        recentPanel.show(content, under: button)
    }

    private func showMainWindow() {
        if !hasFinishedSetup {
            showSetup()
        } else if !app.hasPermissions {
            showPermissionsOnly()
        } else {
            showSettings()
        }
    }

    private func showSetup() {
        let firstUnfinishedStep: SetupView.Step = !app.hasPermissions ? .allow : app.isConnected ? .copy : .connect
        showWindow("setup", title: "") {
            SetupView(
                app: app,
                finish: { [weak self] in
                    UserDefaults.standard.set(true, forKey: "setUp")
                    self?.windows["setup"]?.close()
                },
                resize: { [weak self] height in self?.fitWindow("setup", toContentHeight: height) },
                step: firstUnfinishedStep)
        }
    }

    /// After an update macOS can forget a permission. That needs one small screen, not the whole first run again.
    private func showPermissionsOnly() {
        showWindow("setup", title: "") {
            SetupView(
                app: app,
                finish: { [weak self] in self?.windows["setup"]?.close() },
                resize: { [weak self] height in self?.fitWindow("setup", toContentHeight: height) },
                showsOnlyPermissions: true)
        }
    }

    private func showSettings() {
        showWindow("settings", title: "Hunch") { SettingsView(app: app) }
    }

    /// A system prompt (the Keychain password, say) hands the screen to whichever app was behind it when it closes,
    /// and macOS may turn down a single request to come forward. So float the windows above the rest for a moment,
    /// and keep asking until Hunch is really the front app.
    private func keepWindowsInFront() {
        let visibleWindows = windows.values.filter(\.isVisible)
        guard !visibleWindows.isEmpty else { return showSettings() }
        visibleWindows.forEach {
            $0.level = .floating
            $0.orderFrontRegardless()
        }
        Task {
            for _ in 0..<12 {
                if !NSApp.isActive {
                    NSApp.activate(ignoringOtherApps: true)
                    NSRunningApplication.current.activate(options: [.activateAllWindows])
                }
                visibleWindows.forEach { $0.makeKeyAndOrderFront(nil) }
                try? await Task.sleep(for: .milliseconds(200))
            }
            visibleWindows.forEach { $0.level = .normal }
        }
    }

    /// Makes a window exactly as tall as what's in it, keeping its top edge where it is.
    private func fitWindow(_ name: String, toContentHeight contentHeight: CGFloat) {
        // The first screen reports its height while its window is still being made: keep it for when the window exists.
        contentHeights[name] = contentHeight
        guard let window = windows[name] else { return }
        var frame = window.frame
        // When the content runs under the title bar, the window is exactly as tall as the content.
        // Adding the bar's height there would leave a gap at the bottom.
        let frameHeight = window.styleMask.contains(.fullSizeContentView)
            ? contentHeight
            : window.frameRect(forContentRect: CGRect(x: 0, y: 0, width: frame.width, height: contentHeight)).height
        guard abs(frameHeight - frame.height) > 0.5 else { return }
        frame.origin.y += frame.height - frameHeight
        frame.size.height = frameHeight
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private func showWindow(_ name: String, title: String, _ makeContent: () -> some View) {
        if windows[name] == nil {
            let isSettings = name == "settings"
            let host = NSHostingController(rootView: makeContent())
            if !isSettings {
                // The content already runs under the title bar. Left alone, the host adds the bar's height again
                // and forces the window that much taller than its content.
                host.sizingOptions = []
                host.safeAreaRegions = []
            }
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            if isSettings { window.styleMask.remove(.fullSizeContentView) }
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
            if !isSettings {
                window.setFrame(CGRect(x: 0, y: 0, width: 440, height: contentHeights[name] ?? 300), display: false)
            }
            if let contentHeight = contentHeights[name] { fitWindow(name, toContentHeight: contentHeight) }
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

    // MARK: Menu bar

    /// Never seen, but without it ⌘V does nothing in our own fields.
    private static func makeMainMenu() -> NSMenu {
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let appMenu = NSMenu(title: "Hunch")
        appMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let mainMenu = NSMenu()
        for menu in [appMenu, editMenu] {
            mainMenu.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
        }
        return mainMenu
    }

    static let menuBarIcon: NSImage = {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { _ in
            for (position, opacity) in [1.0, 0.55, 0.3].enumerated() {
                NSColor.black.withAlphaComponent(opacity).setFill()
                let bar = CGRect(x: 1.5 + Double(position) * 4.2, y: 3, width: 2.4, height: 12)
                NSBezierPath(roundedRect: bar, xRadius: 1.2, yRadius: 1.2).fill()
            }
            let outline = NSBezierPath(roundedRect: CGRect(x: 14.4, y: 3.3, width: 1.9, height: 11.4), xRadius: 0.95, yRadius: 0.95)
            outline.lineWidth = 0.7
            outline.setLineDash([1.6, 1.4], count: 2, phase: 0)
            NSColor.black.withAlphaComponent(0.6).setStroke()
            outline.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Hunch"
        return image
    }()
}

final class RecentPanel: NSPanel {
    private(set) var closedDate = Date.distantPast
    private var outsideClickMonitor: Any?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }

    func show(_ content: NSViewController, under button: NSStatusBarButton) {
        guard let buttonFrame = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) else { return }
        contentViewController = content
        let view = content.view
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 0.5
        view.layer?.borderColor = NSColor.separatorColor.cgColor
        let size = view.fittingSize
        let screen = (button.window?.screen ?? NSScreen.main)?.visibleFrame ?? buttonFrame
        // Centred under the icon, kept on the screen.
        let x = min(max(buttonFrame.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        setFrame(NSRect(x: x, y: buttonFrame.minY - 6 - size.height, width: size.width, height: size.height), display: true)
        makeKeyAndOrderFront(nil)
        invalidateShadow()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    override func resignKey() {
        super.resignKey()
        close()
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        if isVisible { closedDate = Date() }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        super.close()
    }
}
