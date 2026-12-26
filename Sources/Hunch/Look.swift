import HunchCore
import SwiftUI

/// The visual language: neutral greys, system type, one red used sparingly.
extension Color {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let rgb = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
    static let paper = pair(0xF6F6F7, 0x1C1C1F)
    static let card = pair(0xFFFFFF, 0x252529)
    static let ink = pair(0x1B1B1D, 0xEFEFF1)
    static let quiet = pair(0x6F6F76, 0x97979F)
    static let line = pair(0xE3E3E6, 0x323237)
    static let wash = pair(0xE9E9EC, 0x303035)
    static let accent = pair(0xF2545B, 0xFF6363)
    static let good = pair(0x1FA85A, 0x4BCB7F)
}

extension Animation {
    /// No bounce: nothing here was thrown.
    static let settle = Animation.spring(duration: 0.28, bounce: 0)
}

extension Clip {
    /// A small picture of what kind of thing this is.
    var symbol: String {
        guard case .text(let text) = content else { return "photo" }
        if isSecret { return "key" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains(where: \.isWhitespace) {
            if trimmed.contains("://") || trimmed.hasPrefix("www.") || trimmed.hasPrefix("git@") { return "link" }
            if trimmed.contains("@"), trimmed.contains("."), !trimmed.contains(where: { ":/".contains($0) }) { return "envelope" }
            if trimmed.count > 5, trimmed.allSatisfy({ $0.isNumber || "+-() ".contains($0) }) { return "phone" }
        }
        if trimmed.contains(where: { "{};=".contains($0) }) { return "chevron.left.forwardslash.chevron.right" }
        return "text.alignleft"
    }
}

/// A key, as printed on the keyboard.
struct Keycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.quiet)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(Color.ink.opacity(0.08), in: .rect(cornerRadius: 5, style: .continuous))
    }
}

/// "Paste ↵": what a key does, for the bar along the bottom.
struct KeyHint: View {
    let title: String
    let keys: [String]

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
            HStack(spacing: 2) { ForEach(keys, id: \.self) { Keycap(label: $0) } }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The one button that moves things forward.
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.paper)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Color.ink.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 7, style: .continuous))
            .opacity(enabled ? 1 : 0.3)
    }
}

/// A smaller, greyer button for everything else.
struct SoftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Color.ink.opacity(configuration.isPressed ? 0.16 : 0.09), in: .rect(cornerRadius: 6, style: .continuous))
    }
}

/// Text that acts like a button, without the furniture.
struct QuietButton: ButtonStyle {
    /// A colour for the one button that needs to stand out.
    var tint: Color?
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint ?? (over || configuration.isPressed ? Color.ink : Color.quiet))
            .padding(.horizontal, 7).frame(height: 24)
            .background(Color.ink.opacity(over ? 0.07 : 0), in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
            .onHover { over = $0 }
    }
}

/// Small pictures of copied images, made once. Decoding a full screenshot for every row redraw is slow.
enum Thumbs {
    private static let cache = NSCache<NSUUID, NSImage>()

    static func image(for clip: Clip) -> NSImage? {
        if let made = cache.object(forKey: clip.id as NSUUID) { return made }
        guard case .image(let data, _, _) = clip.content, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240,
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: small, size: .zero)
        cache.setObject(image, forKey: clip.id as NSUUID)
        return image
    }
}

/// A clip on one line: what it is, what it says, where it came from.
struct ClipRow<Trailing: View>: View {
    let clip: Clip
    let lit: Bool
    @ViewBuilder var trailing: Trailing
    /// True while the pointer is on the "kept private" mark.
    @State var explaining = false

    var body: some View {
        HStack(spacing: 10) {
            if clip.isImage {
                Group {
                    if let image = Thumbs.image(for: clip) { Image(nsImage: image).resizable().scaledToFill() } else { Color.wash }
                }
                .frame(width: 56, height: 36).clipShape(.rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.ink.opacity(0.12)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Image").font(.system(size: 13)).foregroundStyle(Color.ink)
                    Text(clip.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))).font(.system(size: 11)).foregroundStyle(Color.quiet)
                }
            } else {
                Glyph(clip.symbol).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(width: 20)
                Text(clip.title).font(.system(size: 13)).foregroundStyle(Color.ink).lineLimit(1)
                if clip.isSecret {
                    // Looks like a password or key: the model was never shown it.
                    Text("*").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.accent)
                        .frame(width: 18, height: 22).contentShape(.rect)
                        .onHover { explaining = $0 }
                        .help("Looks like a password or key. Not sent to the model.")
                        .accessibilityLabel("Not sent to the model")
                }
            }
            Spacer(minLength: 12)
            Text(explaining ? "Not sent to the model" : clip.app).font(.system(size: 12)).foregroundStyle(explaining ? Color.accent : Color.quiet).lineLimit(1).fixedSize()
            trailing
        }
        .padding(.horizontal, 8).frame(height: clip.isImage ? 48 : 36)
        .background(Color.ink.opacity(lit ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
        .contentShape(.rect)
    }
}

/// Every icon in Hunch: a filled, rounded glyph. The same idea as Habi's icons, where
/// soft geometric shapes are chosen so icons and type read as one family.
func Glyph(_ name: String) -> some View {
    Image(systemName: name).symbolVariant(.fill).fontDesign(.rounded)
}

/// Answers the press itself, at once: the button dips and darkens under the pointer.
struct PressDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.black.opacity(configuration.isPressed ? 0.28 : 0)) }
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
