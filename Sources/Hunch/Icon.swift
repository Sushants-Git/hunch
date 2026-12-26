import AppKit
import SwiftUI

/// The app icon, drawn in code so it can be rebuilt at any size. It is made the way macOS's own glass icons
/// are: a deep coloured ground, and on it a mark that looks cut from frosted glass, lit from above.
enum Icon {
    struct Palette {
        var top: Color, bottom: Color
        /// The light inside the tile, behind the mark.
        var glow: Color
        var cursor: Color
    }

    /// Ten colourings of the same icon: a text cursor caught blinking.
    static let palettes: [Palette] = [
        Palette(top: rgb(0x7A5CFF), bottom: rgb(0x2A1B8F), glow: rgb(0xB79CFF), cursor: rgb(0x7CF7C6)),  // 1 violet, mint
        Palette(top: rgb(0x3A3D46), bottom: rgb(0x0C0D11), glow: rgb(0x8C93A8), cursor: rgb(0xFF6B5E)),  // 2 graphite, coral
        Palette(top: rgb(0xFF8A4C), bottom: rgb(0xE0306A), glow: rgb(0xFFD08A), cursor: rgb(0xFFFFFF)),  // 3 sunset, white
        Palette(top: rgb(0x22C3B6), bottom: rgb(0x0B4F8A), glow: rgb(0x9DF3E4), cursor: rgb(0xFFE27A)),  // 4 teal, gold
        Palette(top: rgb(0x2B3A7A), bottom: rgb(0x0B1030), glow: rgb(0x5C7CFF), cursor: rgb(0x4DB5FF)),  // 5 midnight, electric blue
        Palette(top: rgb(0x26282B), bottom: rgb(0x050505), glow: rgb(0x5A6B3A), cursor: rgb(0xB6F24A)),  // 6 black, lime
        Palette(top: rgb(0x1E9E6A), bottom: rgb(0x0A3F36), glow: rgb(0x8CF0B8), cursor: rgb(0xF3FFE9)),  // 7 forest, cream
        Palette(top: rgb(0xD946C8), bottom: rgb(0x5B1E9E), glow: rgb(0xFF9CE8), cursor: rgb(0xFFE45C)),  // 8 magenta, yellow
        Palette(top: rgb(0x5CC0FF), bottom: rgb(0x1F6FE5), glow: rgb(0xC8EBFF), cursor: rgb(0xFFFFFF)),  // 9 sky, white
        Palette(top: rgb(0xFFFDF8), bottom: rgb(0xE9E2D6), glow: rgb(0xFFFFFF), cursor: rgb(0xFF5A36)),  // 10 paper, orange
    ]
    /// Counts from 0, so this is "9 sky, white" above.
    static let shippedPaletteIndex = 8

    static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static func png(_ palette: Palette) async -> Data {
        let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
        let view = ZStack {
            tile.fill(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
            // Light pooled inside the tile, so the glass on top has something to catch.
            Circle().fill(palette.glow).frame(width: 520, height: 520).blur(radius: 150).opacity(0.55).offset(x: -120, y: -170)
            Circle().fill(palette.cursor).frame(width: 360, height: 360).blur(radius: 150).opacity(0.3).offset(x: 190, y: 190)
            blinkingCursor(palette)
            // The sheen across the top of the whole tile.
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: 1100, height: 620).offset(y: -420)
        }
        .frame(width: 824, height: 824)
        .clipShape(tile)
        .overlay {
            let edge = LinearGradient(
                colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom)
            tile.strokeBorder(edge, lineWidth: 7)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 14, y: 10).frame(width: 1024, height: 1024)
        guard let image = ImageRenderer(content: view).cgImage else { return Data() }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) ?? Data()
    }

    /// One cursor at four moments of a blink: fully there, fading, nearly gone, and the outline where it was.
    private static func blinkingCursor(_ palette: Palette) -> some View {
        HStack(spacing: 62) {
            ForEach(Array([1.0, 0.5, 0.24, 0.0].enumerated()), id: \.offset) { _, strength in
                if strength == 1 {
                    glass(Capsule(), tint: palette.cursor, shade: palette.bottom).frame(width: 70, height: 470)
                } else if strength > 0 {
                    Capsule().fill(palette.cursor.opacity(strength)).frame(width: 70, height: 470)
                } else {
                    Capsule().strokeBorder(palette.cursor.opacity(0.45), style: StrokeStyle(lineWidth: 7, dash: [18, 16]))
                        .frame(width: 70, height: 470)
                }
            }
        }
    }

    /// A shape that looks cut from frosted glass: see-through toward the bottom, a bright lip along the top edge,
    /// and a soft shadow in the tile's own colour underneath.
    private static func glass(_ shape: some Shape, tint: Color, shade: Color) -> some View {
        shape.fill(LinearGradient(colors: [tint.opacity(0.98), tint.opacity(0.62)], startPoint: .top, endPoint: .bottom))
            .overlay { shape.fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
            .overlay {
                let rim = LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                shape.stroke(rim, lineWidth: 5).blendMode(.plusLighter)
            }
            .compositingGroup()
            .shadow(color: shade.opacity(0.55), radius: 26, y: 20)
            .shadow(color: tint.opacity(0.35), radius: 40)
    }
}
