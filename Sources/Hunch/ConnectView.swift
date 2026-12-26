import HunchCore
import SwiftUI

/// Pick how Hunch reaches a model, and see at once whether it works. Used in setup and in Settings.
struct ConnectView: View {
    let app: Hunch
    /// In Settings: show only the chosen connection until asked to change it.
    var compact = false
    @State var choosing = false
    @State private var key = ""
    @State private var complaint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Stays folded while a new model is being checked; opens only when something is wrong.
            if compact, !choosing, app.connected || app.link == .checking {
                chosen
            } else {
                group("Apps you're signed in to", Connection.apps)
                group("Your own API key", Connection.keys).padding(.top, 4)
            }
            below
        }
        .onChange(of: app.connection) { (key, complaint) = ("", nil) }
        // Checking never changes the layout. An open list folds once connected; a folded row opens only on a failure.
        .onChange(of: app.link, initial: true) {
            if app.link == .ok { choosing = false } else if case .failed = app.link { choosing = true }
        }
    }

    private func group(_ title: String, _ connections: [Connection]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.quiet).padding(.leading, 2)
            VStack(spacing: 0) {
                ForEach(connections) { connection in
                    if connection != connections.first { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 50) }
                    row(connection)
                    if connection == app.connection, connection.isKey, !app.hasKey { keyEntry }
                }
            }
            .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
        }
    }

    /// The connection in use, on one line.
    private var chosen: some View {
        let words = switch app.link {
        case .ok: "Connected"
        case .checking: "Checking…"
        case .unknown: app.connection.detail
        case .failed: "Not connected"
        }
        return HStack(spacing: 10) {
            Logo(connection: app.connection)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.connection.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                HStack(spacing: 4) {
                    if app.link == .ok { Circle().fill(Color.good).frame(width: 6, height: 6) }
                    if case .failed = app.link { Circle().fill(Color.accent).frame(width: 6, height: 6) }
                    Text(words).font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
            }
            Spacer()
            Button("Change") { choosing = true }.buttonStyle(SoftButton())
        }
        .padding(.horizontal, 12).frame(height: 52)
        .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
    }

    private func row(_ connection: Connection) -> some View {
        let chosen = app.connection == connection
        return Button {
            app.use(connection)
        } label: {
            HStack(spacing: 10) {
                Logo(connection: connection)
                VStack(alignment: .leading, spacing: 1) {
                    Text(connection.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                    if !connection.isInstalled { Text("Not installed").font(.system(size: 12)).foregroundStyle(Color.quiet) }
                }
                Spacer()
                if !connection.isInstalled {
                    Link("Get", destination: connection.site).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                } else if chosen {
                    status
                } else {
                    Circle().strokeBorder(Color.quiet.opacity(0.4), lineWidth: 1.5).frame(width: 16, height: 16)
                }
            }
            .padding(.horizontal, 12).frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder private var status: some View {
        switch app.link {
        case .checking: ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
        case .ok: Glyph("checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.good).accessibilityLabel("Connected")
        case .failed(.noKey), .unknown: Circle().strokeBorder(Color.ink, lineWidth: 5).frame(width: 16, height: 16)
        case .failed: Glyph("exclamationmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.accent).accessibilityLabel("Not connected")
        }
    }

    /// Where the key goes, directly under the provider it belongs to.
    private var keyEntry: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                SecureField(app.connection.keyHint, text: $key).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(save)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.line) }
                Button("Connect", action: save).buttonStyle(SoftButton()).disabled(key.isEmpty)
            }
            if let complaint { Text(complaint).font(.system(size: 11)).foregroundStyle(Color.accent) }
        }
        .padding(.leading, 50).padding(.trailing, 12).padding(.bottom, 12)
    }

    /// What the chosen connection still needs.
    @ViewBuilder private var below: some View {
        let connection = app.connection
        if connection.isKey, !app.hasKey {
            // The key is asked for right under the provider that was picked.
            EmptyView()
        } else if case .failed(let trouble) = app.link {
            HStack(alignment: .top, spacing: 9) {
                Glyph("exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Color.accent).padding(.top, 2)
                VStack(alignment: .leading, spacing: 8) {
                    Text(trouble.fix).font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("Try Again", action: app.verify).buttonStyle(SoftButton())
                        if connection.isKey { Button("Change Key", action: app.removeKey).buttonStyle(SoftButton()) }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.accent.opacity(0.09), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accent.opacity(0.25)) }
        } else if app.link == .unknown {
            HStack {
                Spacer()
                Button("Test Connection", action: app.verify).buttonStyle(SoftButton())
            }
        } else if connection.isKey, app.connected {
            HStack {
                Spacer()
                Button("Remove Key", action: app.removeKey).buttonStyle(QuietButton())
            }
        }
    }

    private func save() {
        complaint = app.connect(key: key)
        if complaint == nil { key = "" }
    }
}
