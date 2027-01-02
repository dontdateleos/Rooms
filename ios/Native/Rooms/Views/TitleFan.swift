import SwiftUI

/// where the words on the fan are, so its white stripe can be cut to hold them
struct FanWords: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) { value += nextValue() }
}

extension View {
    /// these words sit on the fan: keep a white stripe under them
    func onFan() -> some View { anchorPreference(key: FanWords.self, value: .bounds) { [$0] } }
}

/// The fan with a title printed on it (the owner's pick): the site's wedges turned to open from
/// the bottom right, with one white stripe wide enough for the words on the left. The stripe is
/// measured from the words, so a longer line or bigger type never runs into a black wedge.
struct TitleFan: View {
    static let ink = Color(hex: 0x0D0D0D)
    static let sub = Color(hex: 0x0D0D0D).opacity(0.68)
    /// the space under the words
    static let foot: CGFloat = 20
    /// the wedges above the stripe, as shares of the turn that's left
    private static let wedges: [(from: Double, to: Double)] = [(0, 0.085), (0.19, 0.3), (0.45, 0.6), (0.74, 0.87)]

    @Environment(\.accessibilityReduceMotion) private var calm
    var words: [CGRect]
    var opened: Date
    var running = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: calm || !running)) { tl in
            let open = calm ? 1 : 0.04 + 0.96 * FanBanner.ease((tl.date.timeIntervalSince(opened) - 0.15) / 1.2)
            // it only ever folds away from the words as it drifts, never onto them
            let drift = calm ? 1 : 0.985 + 0.015 * sin(tl.date.timeIntervalSinceReferenceDate * 0.6)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(K.two(0xECEAE3, 0xE8E9EB)))
                ctx.fill(Self.fan(size, words: words, spread: open * drift), with: .color(K.two(0xFF5A1F, 0x000000)))
            }
        }
        .accessibilityHidden(true)
    }

    /// angles are up from the base, from the bottom right corner
    static func fan(_ size: CGSize, words: [CGRect], spread: Double) -> Path {
        let w = Double(size.width), h = Double(size.height), far = 3 * max(w, h)
        func angle(_ x: CGFloat, _ y: CGFloat) -> Double { atan2(h - Double(y), max(1, w - Double(x))) }
        // under the words at their left end, and over them at their right end
        let low = words.map { angle($0.minX, $0.maxY) }.min() ?? angle(0, size.height - foot)
        let high = words.map { angle($0.maxX, $0.minY) }.max() ?? angle(0, size.height * 0.25)
        let top = min(1.2, max(0.27, high + 0.02))
        var p = Path()
        func wedge(_ a: Double, _ b: Double) {
            p.move(to: CGPoint(x: w, y: h))
            p.addLine(to: CGPoint(x: w - far * cos(a), y: h - far * sin(a)))
            p.addLine(to: CGPoint(x: w - far * cos(b), y: h - far * sin(b)))
            p.closeSubpath()
        }
        wedge(0, max(0, low * 0.72))
        for s in wedges {
            func at(_ share: Double) -> Double { Double.pi / 2 - (Double.pi / 2 - (top + (Double.pi / 2 - top) * share)) * spread }
            wedge(at(s.from), at(s.to))
        }
        return p
    }
}
