import SwiftUI
import RoomsKit

/// The opening, every launch: on black, five heads land one after another from the left, each
/// a little over the last, the way the site's symbols overlap, like a sheet going through the
/// press; then Print Run comes up under them. Then it fades and the app is there. Under Reduce
/// Motion it's the finished row, then a fade.
struct SplashView: View {
    /// CI's shot holds it at the end, before it leaves
    var hold = false
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var landed = 0
    @State private var word = false
    @State private var leaving = false

    /// which heads, in which inks: the art direction's own run of colours
    static let row: [Blob] = [Blob.of(head: 1, ink: 0), Blob.of(head: 2, ink: 1), Blob.of(head: 7, ink: 2),
                              Blob.of(head: 13, ink: 1), Blob.of(head: 8, ink: 0)]

    var body: some View {
        GeometryReader { g in
            let size = min(g.size.width / 4.6, 84.0)
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: size * 0.3) {
                    HStack(spacing: -size * 0.28) {
                        ForEach(Self.row.indices, id: \.self) { i in
                            CharacterView(character: Self.row[i], size: size)
                                .blendMode(.multiply)
                                .offset(y: i < landed ? 0 : -size * 0.5)
                                .opacity(i < landed ? 1 : 0)
                        }
                    }
                    .compositingGroup()
                    Text("Print Run")
                        .font(.system(size: size * 0.42, weight: .heavy)).tracking(-0.5)
                        .foregroundStyle(.white)
                        .offset(y: word ? 0 : 10).opacity(word ? 1 : 0)
                }
                .scaleEffect(leaving ? 1.12 : 1)
                .opacity(leaving ? 0 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .opacity(leaving ? 0 : 1)
        }
        .allowsHitTesting(!leaving)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if calm {
            landed = Self.row.count; word = true
            if hold { return }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.3)) { leaving = true }
            try? await Task.sleep(for: .milliseconds(320))
            done(); return
        }
        try? await Task.sleep(for: .milliseconds(120))
        for _ in Self.row.indices {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.62)) { landed += 1 }
            Haptics.tap()
            try? await Task.sleep(for: .milliseconds(150))
        }
        withAnimation(.easeOut(duration: 0.35)) { word = true }
        if hold { return }
        try? await Task.sleep(for: .milliseconds(700))
        withAnimation(.easeIn(duration: 0.38)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(400))
        done()
    }
}
