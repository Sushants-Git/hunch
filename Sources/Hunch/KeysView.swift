import AppKit
import SwiftUI

/// The last screen of setup: the two shortcuts as keys you can actually press.
/// The keys on screen go down with the ones under your fingers, and a row lights up when you get it right.
struct KeysView: View {
    let app: Hunch
    @State private var flags: NSEvent.ModifierFlags = []
    @State private var down: Set<Int> = []
    @State var tried: Set<Int> = []
    /// Told once both shortcuts have been pressed.
    var finished: (Bool) -> Void = { _ in }
    @State private var clicked: String?
    @State private var watching: Any?
    @Environment(\.accessibilityReduceMotion) private var still

    private var rows: [(shortcut: Shortcut, what: String)] { [(app.shortcut, "Text"), (app.imageShortcut, "Images")] }
    /// What is held right now, as a shortcut's modifiers.
    private var held: Int { Shortcut(keyCode: 0, flags: flags, characters: nil).modifiers }

    var body: some View {
        VStack(spacing: 24) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(Array(row.shortcut.keys.enumerated()), id: \.offset) { place, label in
                            BigKey(label: label, down: isDown(label, last: place == row.shortcut.keys.count - 1, in: row.shortcut), lit: tried.contains(index))
                                .onLongPressGesture(minimumDuration: 0, perform: {}) { pressing in clicked = pressing ? "\(index).\(place)" : nil }
                                .scaleEffect(clicked == "\(index).\(place)" ? 0.96 : 1)
                        }
                    }
                    HStack(spacing: 5) {
                        if tried.contains(index) { Glyph("checkmark.circle.fill").foregroundStyle(Color.good).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                        Text(row.what).foregroundStyle(tried.contains(index) ? Color.ink : Color.quiet)
                    }
                    .font(.system(size: 12, weight: .medium)).frame(height: 16)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(row.shortcut.name) pastes \(row.what.lowercased())")
            }
            Text(tried.count == rows.count ? "That's all there is to it." : tried.isEmpty ? "Go on, press them." : "Now the other one.")
                .font(.system(size: 12)).foregroundStyle(Color.quiet).frame(height: 16).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity).padding(.top, 4)
        .animation(still ? nil : .spring(duration: 0.3, bounce: 0.35), value: tried)
        .animation(.easeOut(duration: 0.07), value: down)
        .animation(.easeOut(duration: 0.07), value: flags.rawValue)
        .animation(.easeOut(duration: 0.07), value: clicked)
        .onAppear(perform: start)
        .onChange(of: tried, initial: true) { finished(tried.count == rows.count) }
        .onDisappear(perform: stop)
    }

    private func isDown(_ label: String, last: Bool, in shortcut: Shortcut) -> Bool {
        if !last { return Shortcut(key: 0, modifiers: held, label: "").keys.contains(label) }
        // The letter only counts with exactly this row's modifiers, which is what tells the two rows apart.
        return down.contains(shortcut.key) && held == shortcut.modifiers
    }

    /// While this screen is up the shortcuts are only practice: Hunch lets go of them so the presses land here.
    private func start() {
        app.recording = true
        watching = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { event in
            flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            guard event.type != .flagsChanged else { return event }
            // Return still presses Done, and ⌘Q and friends still work.
            if event.keyCode == 36 || event.keyCode == 76 || flags.contains(.command) { return event }
            if event.type == .keyDown { down.insert(Int(event.keyCode)) } else { down.remove(Int(event.keyCode)) }
            if event.type == .keyDown, let hit = rows.firstIndex(where: { $0.shortcut.key == Int(event.keyCode) && $0.shortcut.modifiers == held }) {
                tried.insert(hit)
            }
            return nil
        }
    }

    private func stop() {
        if let watching { NSEvent.removeMonitor(watching) }
        watching = nil
        app.recording = false
    }
}

/// A keyboard key with some height to it: it sits on a base and goes down when pressed.
struct BigKey: View {
    let label: String
    var down = false
    /// Its shortcut has been pressed correctly.
    var lit = false

    private static let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

    var body: some View {
        Text(label)
            .font(.system(size: label.count > 1 ? 15 : 24, weight: .medium, design: .rounded)).foregroundStyle(lit ? Color.good : Color.ink)
            .frame(minWidth: 58, minHeight: 56).padding(.horizontal, label.count > 1 ? 10 : 0)
            .background {
                Self.shape.fill(Color.card)
                Self.shape.fill(LinearGradient(colors: [Color.ink.opacity(down ? 0.1 : 0.02), Color.ink.opacity(down ? 0.14 : 0.08)], startPoint: .top, endPoint: .bottom))
                Self.shape.fill(Color.good.opacity(lit ? 0.14 : 0))
                Self.shape.strokeBorder(lit ? Color.good.opacity(0.5) : Color.ink.opacity(0.16))
            }
            .offset(y: down ? 4 : 0)
            // The base the key travels into.
            .background { Self.shape.fill(Color.ink.opacity(0.22)).offset(y: 5) }
            .padding(.bottom, 5)
    }
}
