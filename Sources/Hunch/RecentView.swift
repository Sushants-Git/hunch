import HunchCore
import SwiftUI

/// The menu bar popover: recent copies, with an action bar along the bottom.
struct RecentView: View {
    let app: Hunch
    let open: (Destination) -> Void
    @State private var over: Clip.ID?
    @State private var copied: Clip.ID?
    /// True while the footer asks "Forget all?".
    @State var asking = false

    enum Destination { case setup, settings, quit }

    var body: some View {
        VStack(spacing: 0) {
            if !app.ready || !app.connected {
                Button { open(.setup) } label: {
                    HStack(spacing: 10) {
                        Glyph("exclamationmark.circle.fill").font(.system(size: 13)).foregroundStyle(Color.accent).frame(width: 20)
                        Text(app.ready ? "Hunch isn't connected to a model" : "Hunch needs two permissions").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                        Spacer()
                        Text("Set Up").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                    }
                    .padding(.horizontal, 14).frame(height: 40).contentShape(.rect)
                }
                .buttonStyle(.plain)
                Rectangle().fill(Color.line).frame(height: 1)
            }
            if app.history.clips.isEmpty {
                VStack(spacing: 6) {
                    Glyph("doc.on.clipboard").font(.system(size: 18)).foregroundStyle(Color.quiet.opacity(0.7))
                    Text("Nothing copied yet").font(.system(size: 13)).foregroundStyle(Color.quiet)
                }
                .frame(height: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(app.history.clips) { clip in
                            Button {
                                app.copy(clip)
                                copied = clip.id
                            } label: {
                                ClipRow(clip: clip, lit: over == clip.id) {
                                    if copied == clip.id { Glyph("checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.good) }
                                }
                            }
                            .buttonStyle(.plain)
                            .onHover { over = $0 ? clip.id : over == clip.id ? nil : over }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.never)
                .frame(height: min(app.history.clips.reduce(0) { $0 + ($1.isImage ? 48 : 36) }, 336) + 12)
            }
            Rectangle().fill(Color.line).frame(height: 1)
            HStack(spacing: 2) {
                if asking, !app.history.clips.isEmpty {
                    let count = app.history.clips.count
                    Text(count == 1 ? "Forget this copy?" : "Forget all \(count) copies?")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink).padding(.leading, 7)
                    Spacer()
                    Button("Cancel") { asking = false }
                    Button("Forget") {
                        app.forget()
                        asking = false
                    }
                    .buttonStyle(QuietButton(tint: .accent))
                } else {
                    Spacer()
                    if !app.history.clips.isEmpty { Button("Forget All") { asking = true } }
                    Button("Settings") { open(.settings) }
                    Button("Quit") { open(.quit) }
                }
            }
            .onDisappear { asking = false }
            .buttonStyle(QuietButton()).padding(.horizontal, 7).frame(height: 38)
            .background(Color.ink.opacity(0.03))
        }
        .frame(width: 360)
        .background(Color.paper)
    }
}
