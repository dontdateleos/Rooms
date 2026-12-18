import SwiftUI

/// The opening, every launch, to the square-fan mark: on black, the block's bands spread out of
/// its bottom-left corner one after another like a hand of cards, the mark gives a little
/// settle, and PRINT RUN rises underneath in two lines, as the lockup. Then it all swells and
/// fades, and the app is there. Under Reduce Motion it's the lockup, then a fade.
struct SplashView: View {
    /// CI's shot holds it at the end, before it leaves
    var hold = false
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var open = 0.0
    @State private var settleT = 1.0
    @State private var wordT = 0.0
    @State private var runT = 0.0
    @State private var leaving = false

    private static let settle: Frames = [(0, Pose()), (0.4, Pose(sx: 1.035, sy: 0.97)), (0.7, Pose(sx: 0.99, sy: 1.01)), (1, Pose())]
    private static let word: Frames = [(0, Pose(dy: 14, o: 0)), (1, Pose())]

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width * 0.5, 210.0)
            ZStack {
                Color.black.ignoresSafeArea()
                    .opacity(leaving ? 0 : 1)
                VStack(alignment: .leading, spacing: w * 0.07) {
                    FanMark(open: open)
                        .fill(K.cream)
                        .frame(width: w, height: w / FanMark.aspect)
                        .modifier(Play(t: settleT, frames: Self.settle, unit: w, anchor: .bottomLeading))
                    VStack(alignment: .leading, spacing: -w * 0.07) {
                        Text("PRINT").modifier(Play(t: wordT, frames: Self.word))
                        Text("RUN").modifier(Play(t: runT, frames: Self.word))
                    }
                    .font(.system(size: w * 0.27, weight: .black))
                    .foregroundStyle(K.cream)
                }
                .scaleEffect(leaving ? 1.3 : 1)
                .opacity(leaving ? 0 : 1)
                .offset(y: -w * 0.08)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .allowsHitTesting(!leaving)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if calm {
            open = 1; wordT = 1; runT = 1
            if hold { return }
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.3)) { leaving = true }
            try? await Task.sleep(for: .milliseconds(320))
            done(); return
        }
        withAnimation(.linear(duration: 0.95).delay(0.12)) { open = 1 }
        withAnimation(.linear(duration: 0.42).delay(1.0)) { settleT += 1 }
        withAnimation(.linear(duration: 0.4).delay(0.85)) { wordT = 1 }
        withAnimation(.linear(duration: 0.4).delay(0.97)) { runT = 1 }
        try? await Task.sleep(for: .milliseconds(1100))
        Haptics.tap()
        if hold { return }
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(.easeIn(duration: 0.42)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(440))
        done()
    }
}
