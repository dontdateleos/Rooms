import SwiftUI

/// The opening, every launch (#splash and playIntro in index.html, to the new icon): on black,
/// the orange tile pops up, the r draws itself in one stroke, the dot pops on like the
/// characters' eyes, the mark hops, and PRINT RUN rises under it. Then the tile swells and
/// everything fades, and the app is there. Under Reduce Motion it's the icon, then a fade.
struct SplashView: View {
    /// CI's shot holds it at the end, before it leaves
    var hold = false
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var tileT = 0.0
    @State private var draw = 0.0
    @State private var dotT = 0.0
    @State private var hopT = 1.0
    @State private var wordT = 0.0
    @State private var leaving = false

    private static let tileIn: Frames = [(0, Pose(s: 0.6, o: 0)), (0.55, Pose(s: 1.08)), (0.8, Pose(s: 0.98)), (1, Pose())]
    private static let dotIn: Frames = [(0, Pose(sx: 1, sy: 0, o: 0)), (0.6, Pose(sx: 0.94, sy: 1.12)), (1, Pose())]
    private static let hop: Frames = [(0, Pose()), (0.35, Pose(sx: 1.04, sy: 0.97, dy: -0.07)), (0.65, Pose(sx: 0.98, sy: 1.02, dy: 0.01)), (1, Pose())]
    private static let word: Frames = [(0, Pose(dy: 10, o: 0)), (1, Pose())]

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width * 0.42, 180.0)
            ZStack {
                Color.black.ignoresSafeArea()
                    .opacity(leaving ? 0 : 1)
                VStack(spacing: side * 0.16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous).fill(K.orange)
                        ZStack {
                            MarkStroke()
                                .trim(from: 0, to: draw)
                                .stroke(K.cream, style: StrokeStyle(lineWidth: side * 0.728 * 0.28 / 1.04, lineCap: .round, lineJoin: .round))
                            Circle().fill(K.cream)
                                .frame(width: side * 0.728 * 0.28 / 1.04, height: side * 0.728 * 0.28 / 1.04)
                                .modifier(Play(t: dotT, frames: Self.dotIn))
                                .position(x: side * 0.728 * (2 + 62) / 104, y: side * 0.728 * (2 + 62) / 104)
                        }
                        .frame(width: side * 0.728, height: side * 0.728)
                        .modifier(Play(t: hopT, frames: Self.hop, unit: side, anchor: .bottom))
                    }
                    .frame(width: side, height: side)
                    .modifier(Play(t: tileT, frames: Self.tileIn))
                    .scaleEffect(leaving ? 1.35 : 1)
                    Text("PRINT RUN")
                        .font(.system(size: side * 0.3, weight: .black)).fontWidth(.compressed)
                        .tracking(side * 0.012)
                        .foregroundStyle(K.cream)
                        .modifier(Play(t: wordT, frames: Self.word))
                }
                .opacity(leaving ? 0 : 1)
                .offset(y: -side * 0.1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .allowsHitTesting(!leaving)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if calm {
            tileT = 1; draw = 1; dotT = 1; wordT = 1
            if hold { return }
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.3)) { leaving = true }
            try? await Task.sleep(for: .milliseconds(320))
            done(); return
        }
        withAnimation(.linear(duration: 0.42).delay(0.1)) { tileT = 1 }
        withAnimation(.easeInOut(duration: 0.5).delay(0.38)) { draw = 1 }
        withAnimation(.linear(duration: 0.32).delay(0.86)) { dotT = 1 }
        withAnimation(.linear(duration: 0.5).delay(1.12)) { hopT += 1 }
        withAnimation(.linear(duration: 0.45).delay(1.0)) { wordT = 1 }
        try? await Task.sleep(for: .milliseconds(1250))
        Haptics.tap()
        if hold { return }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.easeIn(duration: 0.42)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(440))
        done()
    }
}

/// the r of the mark as one pen stroke, so it can draw itself: up the left, round the corner,
/// out along the top (the mark's own shape, drawn on its 104 box like LogoTile's)
struct MarkStroke: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 104
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + (x + 2) * k, y: r.minY + (y + 2) * k) }
        var p = Path()
        p.move(to: pt(14, 86))
        p.addLine(to: pt(14, 56))
        p.addArc(tangent1End: pt(14, 14), tangent2End: pt(56, 14), radius: 42 * k)
        p.addLine(to: pt(86, 14))
        return p
    }
}
