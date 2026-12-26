import HunchCore
import SwiftUI

extension Color {
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255,
                alpha: 1)
        })
    }

    static let paper = adaptive(light: 0xF6F6F7, dark: 0x1C1C1F)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x252529)
    static let ink = adaptive(light: 0x1B1B1D, dark: 0xEFEFF1)
    static let quiet = adaptive(light: 0x6F6F76, dark: 0x97979F)
    static let line = adaptive(light: 0xE3E3E6, dark: 0x323237)
    static let wash = adaptive(light: 0xE9E9EC, dark: 0x303035)
    static let accent = adaptive(light: 0xF2545B, dark: 0xFF6363)
    static let good = adaptive(light: 0x1FA85A, dark: 0x4BCB7F)
}

extension Animation {
    static let settle = Animation.spring(duration: 0.28, bounce: 0)
}

extension Clip {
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

struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.paper)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Color.ink.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 7, style: .continuous))
            .opacity(isEnabled ? 1 : 0.3)
    }
}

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

struct QuietButton: ButtonStyle {
    var tint: Color?
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint ?? (isHovered || configuration.isPressed ? Color.ink : Color.quiet))
            .padding(.horizontal, 7).frame(height: 24)
            .background(Color.ink.opacity(isHovered ? 0.07 : 0), in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// Small pictures of copied images, made once. Decoding a full screenshot for every row redraw is slow.
enum ThumbnailCache {
    private static let cache = NSCache<NSUUID, NSImage>()

    static func image(for clip: Clip) -> NSImage? {
        if let cached = cache.object(forKey: clip.id as NSUUID) { return cached }
        guard case .image(let data, _, _) = clip.content, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240,
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: thumbnail, size: .zero)
        cache.setObject(image, forKey: clip.id as NSUUID)
        return image
    }
}

struct ClipRow<Trailing: View>: View {
    let clip: Clip
    let isHighlighted: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if clip.isImage {
                Group {
                    if let image = ThumbnailCache.image(for: clip) {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Color.wash
                    }
                }
                .frame(width: 56, height: 36).clipShape(.rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.ink.opacity(0.12)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Image").font(.system(size: 13)).foregroundStyle(Color.ink)
                    Text(clip.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                        .font(.system(size: 11)).foregroundStyle(Color.quiet)
                }
            } else {
                Glyph(clip.symbol).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(width: 20)
                Text(clip.title).font(.system(size: 13)).foregroundStyle(Color.ink).lineLimit(1)
                if clip.isSecret {
                    Text("Not sent").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.quiet)
                        .padding(.horizontal, 6).frame(height: 17)
                        .background(Color.ink.opacity(0.08), in: .capsule)
                        .fixedSize()
                        .help("Looks like a password or key. Not sent to the model.")
                        .accessibilityLabel("Not sent to the model")
                }
            }
            Spacer(minLength: 12)
            Text(clip.app).font(.system(size: 12)).foregroundStyle(Color.quiet).lineLimit(1).fixedSize()
            trailing
        }
        .padding(.horizontal, 8).frame(height: clip.isImage ? 48 : 36)
        .background(Color.ink.opacity(isHighlighted ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
        .contentShape(.rect)
    }
}

/// Every icon in Hunch: a filled, rounded SF Symbol, so icons and type read as one family.
func Glyph(_ name: String) -> some View {
    Image(systemName: name).symbolVariant(.fill).fontDesign(.rounded)
}

struct PressDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.black.opacity(configuration.isPressed ? 0.28 : 0))
            }
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
