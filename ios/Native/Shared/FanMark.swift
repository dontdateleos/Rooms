import SwiftUI

/// The mark (the owner's "square fan"): a block a little wider than tall, with three white
/// wedges fanning out of its bottom-left corner. Measured off the owner's artwork: four bands,
/// each between two angles in degrees up from the base, all pointing back to that corner.
struct FanMark: Shape {
    static let aspect: CGFloat = 418.0 / 339.0
    static let bands: [(from: Double, to: Double)] = [(56.8, 90), (33.6, 49.8), (15.0, 26.3), (0, 10.2)]

    /// 0: every band folded up against the left edge; 1: fanned out. The bands follow each
    /// other down, the top one first, like a hand of cards being spread
    var open: Double = 1
    var animatableData: Double {
        get { open }
        set { open = newValue }
    }

    func path(in r: CGRect) -> Path {
        var w = r.width, h = w / Self.aspect
        if h > r.height { h = r.height; w = h * Self.aspect }
        let box = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
        let o = CGPoint(x: box.minX, y: box.maxY)
        let far = (w + h) * 2
        func pt(_ deg: Double) -> CGPoint {
            let a = CGFloat(deg * Double.pi / 180)
            return CGPoint(x: o.x + far * CoreGraphics.cos(a), y: o.y - far * CoreGraphics.sin(a))
        }
        var p = Path()
        for (i, b) in Self.bands.enumerated() {
            let t = min(1, max(0, (open - Double(i) * 0.18) / 0.46))
            let e = t * t * (3 - 2 * t)
            let a0 = 90 - (90 - b.from) * e, a1 = 90 - (90 - b.to) * e
            guard a1 - a0 > 0.01 else { continue }
            var wedge = Path()
            wedge.move(to: o)
            wedge.addLine(to: pt(a0))
            wedge.addLine(to: pt(a1))
            wedge.closeSubpath()
            p.addPath(wedge.intersection(Path(box)))
        }
        return p
    }
}

/// the app icon as a view (the widget and Live Activity): the cream mark on the black tile
struct LogoTile: View {
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Color.black
                FanMark().fill(Color(red: 0xFC / 255, green: 0xF7 / 255, blue: 0xF3 / 255))
                    .frame(width: s * 0.62, height: s * 0.62)
            }
            .frame(width: s, height: s)
            .clipShape(RoundedRectangle(cornerRadius: s * 0.2237, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
