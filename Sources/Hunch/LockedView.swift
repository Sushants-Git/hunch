import SwiftUI

/// Shown before macOS asks for a password, so the prompt isn't a surprise.
struct LockedView: View {
    let app: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Glyph("lock.fill").font(.system(size: 13, weight: .semibold))
                .glossyTile(Color(red: 1, green: 0.5, blue: 0.47), Color(red: 0.82, green: 0.22, blue: 0.22))
            VStack(alignment: .leading, spacing: 2) {
                Text("Older copies are locked").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                Text("Hunch works without them. To get them back, macOS will ask for your password.")
                    .font(.system(size: 11)).lineSpacing(2).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Unlock", action: app.unlock).buttonStyle(SoftButton())
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}
