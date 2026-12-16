import SwiftUI
import WidgetKit

// The app's own colours and the logo (the orange tile), for the widget and the lock screen.
enum Look {
    static let ground = Color(hex: "#16131C")
    static let card = Color(hex: "#1D1A25")
    static let ink = Color(hex: "#F4EDE2")
    static let mute = Color(hex: "#A099B4")
    static let pink = Color(hex: "#F7B3CF")
    static let orange = Color(hex: "#FF5702")
    static func kind(_ k: String) -> Color {
        switch k {
        case "film": return Color(hex: "#FFB36B")
        case "tv": return Color(hex: "#F5A3C7")
        case "book": return Color(hex: "#FFE86A")
        case "game": return Color(hex: "#9EF0C9")
        default: return Color(hex: "#B9A6FF")
        }
    }
}

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r, g, b: Double
        if h.count == 6 { r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255 }
        else { r = 0.97; g = 0.70; b = 0.81 }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

/// the mark, on the app's 100 grid: the arch's corner (round ends) and the dot under it
struct RoomsMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 86))
        p.addLine(to: CGPoint(x: 0, y: 56))
        p.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: 56, y: 0), radius: 56)
        p.addLine(to: CGPoint(x: 86, y: 0))
        p.addArc(tangent1End: CGPoint(x: 100, y: 0), tangent2End: CGPoint(x: 100, y: 14), radius: 14)
        p.addArc(tangent1End: CGPoint(x: 100, y: 28), tangent2End: CGPoint(x: 86, y: 28), radius: 14)
        p.addLine(to: CGPoint(x: 56, y: 28))
        p.addArc(tangent1End: CGPoint(x: 28, y: 28), tangent2End: CGPoint(x: 28, y: 56), radius: 28)
        p.addLine(to: CGPoint(x: 28, y: 86))
        p.addArc(tangent1End: CGPoint(x: 28, y: 100), tangent2End: CGPoint(x: 14, y: 100), radius: 14)
        p.addArc(tangent1End: CGPoint(x: 0, y: 100), tangent2End: CGPoint(x: 0, y: 86), radius: 14)
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: 48, y: 48, width: 28, height: 28))
        // the app draws it in a 104 box (-2...102), so it sits just inside the tile's edges
        let k = min(r.width, r.height) / 104
        return p.applying(CGAffineTransform(translationX: r.minX + 2 * k, y: r.minY + 2 * k).scaledBy(x: k, y: k))
    }
}

/// the app icon: the white mark on the orange tile at 70%, clear of the rounded corners
struct LogoTile: View {
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Look.orange
                RoomsMark().fill(Color.white)
                    .frame(width: s * 0.728, height: s * 0.728)
            }
            .frame(width: s, height: s)
            .clipShape(RoundedRectangle(cornerRadius: s * 0.2237, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

extension View {
    /// iOS 17 wants the widget's background declared; older systems just paint it
    @ViewBuilder func widgetGround(_ c: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) { self.containerBackground(c, for: .widget) }
        else { self.background(c) }
    }
}

func starText(_ stars: Double) -> String {
    let full = Int(stars.rounded(.down)), half = stars - Double(full) >= 0.5
    return String(repeating: "★", count: full) + (half ? "½" : "")
}
