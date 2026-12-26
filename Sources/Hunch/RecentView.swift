import HunchCore
import SwiftUI

struct RecentView: View {
    let app: AppModel
    let open: (Destination) -> Void
    @State private var hoveredClipID: Clip.ID?
    @State private var copiedClipID: Clip.ID?
    @State var isConfirmingForget = false

    enum Destination { case setup, settings, quit }

    var body: some View {
        VStack(spacing: 0) {
            if !app.hasPermissions || !app.isConnected {
                Button { open(.setup) } label: {
                    HStack(spacing: 10) {
                        Glyph("exclamationmark.circle.fill").font(.system(size: 13)).foregroundStyle(Color.accent).frame(width: 20)
                        Text(app.hasPermissions ? "Hunch isn't connected to a model" : "Hunch needs two permissions")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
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
                                copiedClipID = clip.id
                            } label: {
                                ClipRow(clip: clip, isHighlighted: hoveredClipID == clip.id) {
                                    if copiedClipID == clip.id {
                                        Glyph("checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.good)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .onHover { isHovering in
                                // Leaving a row only clears the highlight if no other row has taken it since.
                                if isHovering {
                                    hoveredClipID = clip.id
                                } else if hoveredClipID == clip.id {
                                    hoveredClipID = nil
                                }
                            }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.never)
                .frame(height: min(app.history.clips.reduce(0) { $0 + ($1.isImage ? 48 : 36) }, 336) + 12)
            }
            Rectangle().fill(Color.line).frame(height: 1)
            HStack(spacing: 2) {
                if isConfirmingForget, !app.history.clips.isEmpty {
                    let count = app.history.clips.count
                    Text(count == 1 ? "Forget this copy?" : "Forget all \(count) copies?")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink).padding(.leading, 7)
                    Spacer()
                    Button("Cancel") { isConfirmingForget = false }
                    Button("Forget") {
                        app.forgetHistory()
                        isConfirmingForget = false
                    }
                    .buttonStyle(QuietButton(tint: .accent))
                } else {
                    Spacer()
                    if !app.history.clips.isEmpty { Button("Forget All") { isConfirmingForget = true } }
                    Button("Settings") { open(.settings) }
                    Button("Quit") { open(.quit) }
                }
            }
            .onDisappear { isConfirmingForget = false }
            .buttonStyle(QuietButton()).padding(.horizontal, 7).frame(height: 38)
            .background(Color.ink.opacity(0.03))
        }
        .frame(width: 360)
        .background(Color.paper)
    }
}
