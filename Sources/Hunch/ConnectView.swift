import HunchCore
import SwiftUI

/// Pick how Hunch reaches a model, and see at once whether it works. Used in setup and in Settings.
struct ConnectView: View {
    let app: AppModel
    /// In Settings: show only the chosen connection until asked to change it.
    var compact = false
    @State var isChoosing = false
    @State private var keyDraft = ""
    @State private var keyProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Stays folded while a new model is being checked; opens only when something is wrong.
            if compact, !isChoosing, app.isConnected || app.connectionStatus == .checking {
                chosenConnectionRow
            } else {
                connectionGroup("Apps you're signed in to", Connection.apps)
                connectionGroup("Your own API key", Connection.apiKeyProviders).padding(.top, 4)
            }
            statusFooter
        }
        .onChange(of: app.connection) {
            keyDraft = ""
            keyProblem = nil
        }
        // Checking never changes the layout. An open list folds once connected; a folded row opens only on a failure.
        .onChange(of: app.connectionStatus, initial: true) {
            if app.connectionStatus == .ok {
                isChoosing = false
            } else if case .failed = app.connectionStatus {
                isChoosing = true
            }
        }
    }

    private func connectionGroup(_ title: String, _ connections: [Connection]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.quiet).padding(.leading, 2)
            VStack(spacing: 0) {
                ForEach(connections) { connection in
                    if connection != connections.first { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 50) }
                    connectionRow(connection)
                    if connection == app.connection, connection.usesAPIKey, !app.hasAPIKey { keyEntry }
                }
            }
            .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
        }
    }

    private var chosenConnectionRow: some View {
        let statusText = switch app.connectionStatus {
        case .ok: "Connected"
        case .checking: "Checking…"
        case .unknown: app.connection.planDescription
        case .failed: "Not connected"
        }
        return HStack(spacing: 10) {
            Logo(connection: app.connection)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.connection.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                HStack(spacing: 4) {
                    if app.connectionStatus == .ok { Circle().fill(Color.good).frame(width: 6, height: 6) }
                    if case .failed = app.connectionStatus { Circle().fill(Color.accent).frame(width: 6, height: 6) }
                    Text(statusText).font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
            }
            Spacer()
            Button("Change") { isChoosing = true }.buttonStyle(SoftButton())
        }
        .padding(.horizontal, 12).frame(height: 52)
        .background(Color.card, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line) }
    }

    private func connectionRow(_ connection: Connection) -> some View {
        let isChosen = app.connection == connection
        return Button {
            app.useConnection(connection)
        } label: {
            HStack(spacing: 10) {
                Logo(connection: connection)
                VStack(alignment: .leading, spacing: 1) {
                    Text(connection.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                    if !connection.isInstalled { Text("Not installed").font(.system(size: 12)).foregroundStyle(Color.quiet) }
                }
                Spacer()
                if !connection.isInstalled {
                    Link("Get", destination: connection.websiteURL)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                } else if isChosen {
                    statusIcon
                } else {
                    Circle().strokeBorder(Color.quiet.opacity(0.4), lineWidth: 1.5).frame(width: 16, height: 16)
                }
            }
            .padding(.horizontal, 12).frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var statusIcon: some View {
        switch app.connectionStatus {
        case .checking:
            ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
        case .ok:
            Glyph("checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.good).accessibilityLabel("Connected")
        case .failed(.noKey), .unknown:
            Circle().strokeBorder(Color.ink, lineWidth: 5).frame(width: 16, height: 16)
        case .failed:
            Glyph("exclamationmark.circle.fill").font(.system(size: 16)).foregroundStyle(Color.accent)
                .accessibilityLabel("Not connected")
        }
    }

    private var keyEntry: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                SecureField(app.connection.keyPlaceholder, text: $keyDraft)
                    .textFieldStyle(.plain).font(.system(size: 13)).onSubmit(saveKey)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Color.ink.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.line) }
                Button("Connect", action: saveKey).buttonStyle(SoftButton()).disabled(keyDraft.isEmpty)
            }
            if let keyProblem { Text(keyProblem).font(.system(size: 11)).foregroundStyle(Color.accent) }
        }
        .padding(.leading, 50).padding(.trailing, 12).padding(.bottom, 12)
    }

    @ViewBuilder private var statusFooter: some View {
        let connection = app.connection
        if connection.usesAPIKey, !app.hasAPIKey {
            // The key is asked for right under the provider that was picked.
            EmptyView()
        } else if case .failed(let error) = app.connectionStatus {
            HStack(alignment: .top, spacing: 9) {
                Glyph("exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Color.accent).padding(.top, 2)
                VStack(alignment: .leading, spacing: 8) {
                    Text(error.howToFix)
                        .font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("Try Again", action: app.verifyConnection).buttonStyle(SoftButton())
                        if connection.usesAPIKey { Button("Change Key", action: app.removeKey).buttonStyle(SoftButton()) }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.accent.opacity(0.09), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accent.opacity(0.25)) }
        } else if app.connectionStatus == .unknown {
            HStack {
                Spacer()
                Button("Test Connection", action: app.verifyConnection).buttonStyle(SoftButton())
            }
        } else if connection.usesAPIKey, app.isConnected {
            HStack {
                Spacer()
                Button("Remove Key", action: app.removeKey).buttonStyle(QuietButton())
            }
        }
    }

    private func saveKey() {
        keyProblem = app.connect(key: keyDraft)
        if keyProblem == nil { keyDraft = "" }
    }
}
