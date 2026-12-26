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
        /// 0: an H with the text cursor after it. 1: an H built from two text cursors. 2: the cursor alone, with a spark.
        var mark: Int
    }

    /// Ten colourings of the same icon: a text cursor caught blinking.
    static let palettes: [Palette] = [
        Palette(top: rgb(0x7A5CFF), bottom: rgb(0x2A1B8F), glow: rgb(0xB79CFF), cursor: rgb(0x7CF7C6), mark: 6),  // 1 violet, mint
        Palette(top: rgb(0x3A3D46), bottom: rgb(0x0C0D11), glow: rgb(0x8C93A8), cursor: rgb(0xFF6B5E), mark: 6),  // 2 graphite, coral
        Palette(top: rgb(0xFF8A4C), bottom: rgb(0xE0306A), glow: rgb(0xFFD08A), cursor: rgb(0xFFFFFF), mark: 6),  // 3 sunset, white
        Palette(top: rgb(0x22C3B6), bottom: rgb(0x0B4F8A), glow: rgb(0x9DF3E4), cursor: rgb(0xFFE27A), mark: 6),  // 4 teal, gold
        Palette(top: rgb(0x2B3A7A), bottom: rgb(0x0B1030), glow: rgb(0x5C7CFF), cursor: rgb(0x4DB5FF), mark: 6),  // 5 midnight, electric blue
        Palette(top: rgb(0x26282B), bottom: rgb(0x050505), glow: rgb(0x5A6B3A), cursor: rgb(0xB6F24A), mark: 6),  // 6 black, lime
        Palette(top: rgb(0x1E9E6A), bottom: rgb(0x0A3F36), glow: rgb(0x8CF0B8), cursor: rgb(0xF3FFE9), mark: 6),  // 7 forest, cream
        Palette(top: rgb(0xD946C8), bottom: rgb(0x5B1E9E), glow: rgb(0xFF9CE8), cursor: rgb(0xFFE45C), mark: 6),  // 8 magenta, yellow
        Palette(top: rgb(0x5CC0FF), bottom: rgb(0x1F6FE5), glow: rgb(0xC8EBFF), cursor: rgb(0xFFFFFF), mark: 6),  // 9 sky, white
        Palette(top: rgb(0xFFFDF8), bottom: rgb(0xE9E2D6), glow: rgb(0xFFFFFF), cursor: rgb(0xFF5A36), mark: 6),  // 10 paper, orange
    ]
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
            mark(palette)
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

    @ViewBuilder private static func mark(_ palette: Palette) -> some View {
        let shade = palette.bottom
        switch palette.mark {
        case 1:
            glass(CursorH(solid: 64), tint: .white, shade: shade)
                .frame(width: 440, height: 400)
        case 2:
            ZStack {
                glass(Capsule(), tint: .white, shade: shade).frame(width: 84, height: 460).offset(x: -110, y: 10)
                glass(Spark(), tint: palette.cursor, shade: shade).frame(width: 290, height: 290).offset(x: 110, y: -90)
                glass(Spark(), tint: palette.cursor, shade: shade).frame(width: 120, height: 120).offset(x: 210, y: 130)
            }
        case 3:
            // On, off, on, off, left to right: the cursor caught at four moments.
            HStack(spacing: 46) {
                glass(Letter(mono: true), tint: .white, shade: shade).frame(width: 230, height: 380)
                HStack(spacing: 40) {
                    ForEach(0..<4, id: \.self) { slot in
                        if slot % 2 == 0 { glass(Capsule(), tint: palette.cursor, shade: shade).frame(width: 40, height: 440) } else {
                            Capsule().strokeBorder(palette.cursor.opacity(0.5), style: StrokeStyle(lineWidth: 6, dash: [16, 14])).frame(width: 40, height: 440)
                        }
                    }
                }
            }
        case 4:
            // The H's own second stroke is the cursor, mid-blink: there, gone, there, gone.
            ZStack {
                glass(Letter(mono: true, open: true), tint: .white, shade: shade).frame(width: 260, height: 400).offset(x: -40)
                VStack(spacing: 34) { ForEach(0..<3, id: \.self) { _ in glass(Capsule(), tint: palette.cursor, shade: shade).frame(width: 62, height: 110) } }.offset(x: 150)
            }
        case 5:
            // A solid cursor and the empty place where it was a moment ago.
            HStack(spacing: 50) {
                glass(Letter(mono: true), tint: .white, shade: shade).frame(width: 250, height: 390)
                glass(Capsule(), tint: palette.cursor, shade: shade).frame(width: 48, height: 470)
                Capsule().strokeBorder(palette.cursor.opacity(0.55), lineWidth: 7).frame(width: 48, height: 470)
            }
        case 6:
            // One cursor at four moments of a blink: fully there, fading, nearly gone, and the outline where it was.
            HStack(spacing: 62) {
                ForEach(Array([1.0, 0.5, 0.24, 0.0].enumerated()), id: \.offset) { _, strength in
                    if strength == 1 {
                        glass(Capsule(), tint: palette.cursor, shade: shade).frame(width: 70, height: 470)
                    } else if strength > 0 {
                        Capsule().fill(palette.cursor.opacity(strength)).frame(width: 70, height: 470)
                    } else {
                        Capsule().strokeBorder(palette.cursor.opacity(0.45), style: StrokeStyle(lineWidth: 7, dash: [18, 16]))
                            .frame(width: 70, height: 470)
                    }
                }
            }
        default:
            ZStack {
                glass(Letter(), tint: .white, shade: shade).frame(width: 300, height: 380).offset(x: -70)
                glass(Capsule(), tint: palette.cursor, shade: shade).frame(width: 54, height: 500).offset(x: 180)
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

/// A plain, heavy H with softly rounded corners. `mono` draws it the way a typewriter face does: even,
/// thinner strokes with flat ends and a small slab at each foot and head. `open` leaves off the right stem.
nonisolated struct Letter: Shape {
    var mono = false
    var open = false

    func path(in rect: CGRect) -> Path {
        let thick = rect.width * (mono ? 0.2 : 0.29)
        let corner = mono ? CGSize(width: 6, height: 6) : CGSize(width: 26, height: 26)
        var path = Path()
        var stems = [rect.minX + (mono ? thick * 0.55 : 0)]
        if !open { stems.append(rect.maxX - thick - (mono ? thick * 0.55 : 0)) }
        for x in stems {
            path.addRoundedRect(in: CGRect(x: x, y: rect.minY, width: thick, height: rect.height), cornerSize: corner, style: .continuous)
            // The slabs that make it read as typed, not drawn.
            if mono {
                for y in [rect.minY, rect.maxY - thick * 0.8] {
                    path.addRoundedRect(in: CGRect(x: x - thick * 0.55, y: y, width: thick * 2.1, height: thick * 0.8), cornerSize: corner, style: .continuous)
                }
            }
        }
        let reach = open ? rect.maxX - thick * 0.2 : stems[1] + 8
        path.addRect(CGRect(x: stems[0] + thick - 8, y: rect.midY - thick * (mono ? 0.4 : 0.5), width: reach - stems[0] - thick + 8, height: thick * (mono ? 0.8 : 1)))
        // One outline, so the glass has no seams where the bars meet.
        return Path(path.cgPath.normalized(using: .winding))
    }
}
