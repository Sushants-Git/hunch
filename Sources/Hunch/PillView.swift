import HunchCore
import SwiftUI

/// The small panel that appears by the caret.
struct PillView: View {
    let app: Hunch
    /// Offscreen pictures can't draw blur, so they ask for a plain surface.
    var plain = false
    /// Keeps the last contents around while the panel fades out.
    @State private var last: Pill?
    @Environment(\.accessibilityReduceMotion) private var still

    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        let open = app.pill != nil
        let corner: Alignment = app.above ? .bottomLeading : .topLeading
        ZStack(alignment: corner) {
            if let pill = app.pill ?? last {
                contents(pill)
                    .background { if plain { Color.paper } else { Glass() } }
                    .clipShape(Self.shape)
                    .overlay { Self.shape.strokeBorder(Color.ink.opacity(0.12)) }
                    .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
                    .opacity(open ? 1 : 0)
                    .scaleEffect(open || still ? 1 : 0.97, anchor: app.above ? .bottomLeading : .topLeading)
            }
        }
        .padding(PillPanel.margin)
        .frame(width: PillPanel.size.width, height: PillPanel.size.height, alignment: corner)
        .animation(open ? .settle : .easeOut(duration: 0.14), value: app.pill)
        .onChange(of: app.pill, initial: true) { _, now in if let now { last = now } }
    }

    @ViewBuilder private func contents(_ pill: Pill) -> some View {
        switch pill {
        case .looking:
            line { ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16) } text: { "Finding the right copy" } hint: {
                KeyHint(title: "Cancel", keys: ["esc"])
            }
        case .pasted(let text, let others):
            line { Glyph("checkmark.circle.fill").foregroundStyle(Color.good) } text: { text } hint: {
                if !others.isEmpty { KeyHint(title: "Not it?", keys: app.shortcut.keys) }
            }
        case .note(let text, let symbol):
            line { Glyph(symbol).foregroundStyle(Color.quiet) } text: { text } hint: { EmptyView() }
        case .fix(let text):
            Button(action: app.fix) {
                line { Glyph("exclamationmark.triangle.fill").foregroundStyle(Color.accent) } text: { text } hint: { KeyHint(title: "Fix", keys: ["↵"]) }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .allow(let permission):
            Button(action: app.grant) {
                line { Glyph("lock.fill").foregroundStyle(Color.accent) } text: {
                    permission == .accessibility ? "Hunch needs Accessibility" : "Hunch needs Screen Recording"
                } hint: { KeyHint(title: "Grant", keys: ["↵"]) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .pick(let clips):
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(clips.enumerated()), id: \.element.id) { index, clip in
                        Button { app.choose(index) } label: {
                            ClipRow(clip: clip, lit: index == app.selected) { Keycap(label: "\(index + 1)") }
                        }
                        .buttonStyle(.plain)
                        .onHover { if $0 { app.select(index) } }
                    }
                }
                .padding(6)
                Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1)
                HStack(spacing: 14) {
                    Text(app.stumped ? "Nothing fits. Pick one" : app.blind ? "Can't see your screen" : !app.unsure ? "Pick another" : clips.count == 1 ? "Not sure. Paste this?" : "Not sure which. Pick one").font(.system(size: 12, weight: .medium)).foregroundStyle(app.blind ? Color.accent : Color.quiet)
                    Spacer()
                    KeyHint(title: "Paste", keys: ["↵"])
                    KeyHint(title: "Close", keys: ["esc"])
                }
                .padding(.horizontal, 12).frame(height: 36)
                .background(Color.ink.opacity(0.03))
            }
            .frame(width: 380)
        }
    }

    private func line(@ViewBuilder icon: () -> some View, text: () -> String, @ViewBuilder hint: () -> some View) -> some View {
        HStack(spacing: 9) {
            icon().font(.system(size: 13, weight: .medium)).frame(width: 16)
            Text(text()).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1).truncationMode(.middle)
            hint().fixedSize().padding(.leading, 8)
        }
        .padding(.leading, 12).padding(.trailing, 10).frame(height: 40)
        .frame(maxWidth: 400, alignment: .leading).fixedSize(horizontal: true, vertical: false)
    }
}

/// The floating panel's surface: the system's glass where there is one, frosted blur before that.
private struct Glass: View {
    var body: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 12, style: .continuous))
        } else {
            Blur()
        }
    }
}

private struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        (view.material, view.blendingMode, view.state) = (.hudWindow, .behindWindow, .active)
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Floats above everything and never takes focus from the field being pasted into.
final class PillPanel: NSPanel {
    static let size = CGSize(width: 456, height: 290)
    static let margin: CGFloat = 28

    private let app: Hunch

    init(app: Hunch) {
        self.app = app
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        // Transient: steps aside for Mission Control and comes back afterwards.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        (isOpaque, hasShadow, hidesOnDeactivate, backgroundColor) = (false, false, false, .clear)
        contentView = NSHostingView(rootView: PillView(app: app))
    }

    override var canBecomeKey: Bool { false }

    func place(at point: CGPoint) {
        let screen = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(point.x - Self.margin, screen.minX - Self.margin), screen.maxX - Self.size.width + Self.margin)
        // Below the field, or above it when there's no room.
        let below = point.y - 6 + Self.margin - Self.size.height
        // Above, the bubble grows upward from just over the line of text, so it stays next to the cursor.
        app.above = below < screen.minY - Self.margin
        let y = app.above ? min(point.y + 26 - Self.margin, screen.maxY - Self.size.height + Self.margin) : below
        setFrameOrigin(CGPoint(x: x, y: y))
    }
}
