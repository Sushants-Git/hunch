import AppKit
import SwiftUI

/// The last screen of setup: the two shortcuts as keys you can actually press.
struct KeysView: View {
    let app: AppModel
    @State private var heldModifierFlags: NSEvent.ModifierFlags = []
    @State private var pressedKeyCodes: Set<Int> = []
    @State var triedRows: Set<Int> = []
    var onAllTriedChange: (Bool) -> Void = { _ in }
    /// The on-screen key under the mouse button, as "row.key".
    @State private var clickedKeyID: String?
    @State private var keyMonitor: Any?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rows: [(shortcut: Shortcut, pastes: String)] { [(app.textShortcut, "Text"), (app.imageShortcut, "Images")] }
    private var heldModifiers: Int { Shortcut(keyCode: 0, flags: heldModifierFlags, characters: nil).modifiers }

    var body: some View {
        VStack(spacing: 24) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                let isTried = triedRows.contains(rowIndex)
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        let labels = row.shortcut.keyLabels
                        ForEach(Array(labels.enumerated()), id: \.offset) { keyIndex, label in
                            let keyID = "\(rowIndex).\(keyIndex)"
                            let isDown = isDown(label, isLastKey: keyIndex == labels.count - 1, in: row.shortcut)
                            BigKey(label: label, isDown: isDown, isHighlighted: isTried)
                                .onLongPressGesture(minimumDuration: 0, perform: {}) { isPressing in
                                    clickedKeyID = isPressing ? keyID : nil
                                }
                                .scaleEffect(clickedKeyID == keyID ? 0.96 : 1)
                        }
                    }
                    HStack(spacing: 5) {
                        if isTried {
                            Glyph("checkmark.circle.fill").foregroundStyle(Color.good)
                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                        }
                        Text(row.pastes).foregroundStyle(isTried ? Color.ink : Color.quiet)
                    }
                    .font(.system(size: 12, weight: .medium)).frame(height: 16)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.shortcut.name) pastes \(row.pastes.lowercased())")
            }
            Text(encouragement)
                .font(.system(size: 12)).foregroundStyle(Color.quiet).frame(height: 16).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity).padding(.top, 4)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.35), value: triedRows)
        .animation(.easeOut(duration: 0.07), value: pressedKeyCodes)
        .animation(.easeOut(duration: 0.07), value: heldModifierFlags.rawValue)
        .animation(.easeOut(duration: 0.07), value: clickedKeyID)
        .onAppear(perform: startWatchingKeys)
        .onChange(of: triedRows, initial: true) { onAllTriedChange(triedRows.count == rows.count) }
        .onDisappear(perform: stopWatchingKeys)
    }

    private var encouragement: String {
        if triedRows.count == rows.count { return "That's all there is to it." }
        return triedRows.isEmpty ? "Go on, press them." : "Now the other one."
    }

    private func isDown(_ label: String, isLastKey: Bool, in shortcut: Shortcut) -> Bool {
        // Every key but the last is a modifier.
        if !isLastKey { return Shortcut(key: 0, modifiers: heldModifiers, label: "").keyLabels.contains(label) }
        // The letter only counts with exactly this row's modifiers, which is what tells the two rows apart.
        return pressedKeyCodes.contains(shortcut.key) && heldModifiers == shortcut.modifiers
    }

    /// While this screen is up the shortcuts are only practice: Hunch lets go of them so the presses land here.
    private func startWatchingKeys() {
        app.isRecordingShortcut = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { event in
            heldModifierFlags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            guard event.type != .flagsChanged else { return event }
            // Return and Enter still press Done, and ⌘Q and friends still work.
            let isReturnOrEnter = event.keyCode == 36 || event.keyCode == 76
            if isReturnOrEnter || heldModifierFlags.contains(.command) { return event }
            let keyCode = Int(event.keyCode)
            if event.type == .keyDown { pressedKeyCodes.insert(keyCode) } else { pressedKeyCodes.remove(keyCode) }
            if event.type == .keyDown,
               let matchedRow = rows.firstIndex(where: { $0.shortcut.key == keyCode && $0.shortcut.modifiers == heldModifiers }) {
                triedRows.insert(matchedRow)
            }
            return nil
        }
    }

    private func stopWatchingKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        app.isRecordingShortcut = false
    }
}

struct BigKey: View {
    let label: String
    var isDown = false
    var isHighlighted = false

    private static let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

    var body: some View {
        let shading = LinearGradient(
            colors: [Color.ink.opacity(isDown ? 0.1 : 0.02), Color.ink.opacity(isDown ? 0.14 : 0.08)],
            startPoint: .top, endPoint: .bottom)
        Text(label)
            .font(.system(size: label.count > 1 ? 15 : 24, weight: .medium, design: .rounded))
            .foregroundStyle(isHighlighted ? Color.good : Color.ink)
            .frame(minWidth: 58, minHeight: 56).padding(.horizontal, label.count > 1 ? 10 : 0)
            .background {
                Self.shape.fill(Color.card)
                Self.shape.fill(shading)
                Self.shape.fill(Color.good.opacity(isHighlighted ? 0.14 : 0))
                Self.shape.strokeBorder(isHighlighted ? Color.good.opacity(0.5) : Color.ink.opacity(0.16))
            }
            .offset(y: isDown ? 4 : 0)
            // The base the key travels into.
            .background { Self.shape.fill(Color.ink.opacity(0.22)).offset(y: 5) }
            .padding(.bottom, 5)
    }
}
