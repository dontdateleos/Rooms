import SwiftUI
import RoomsKit

/// The Keynote look on one page (`-screen styles`): type, colours, buttons, scores,
/// characters and covers, so a change to K is checked by eye in one screenshot.
struct StylesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snap = model.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Keynote").font(K.display).foregroundStyle(K.text)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Title 28 bold").font(K.title)
                    Text("Section 20 bold").font(K.section)
                    Text("Row 16 semibold").font(K.row)
                    Text("Sub 13 regular, secondary").font(K.sub).foregroundStyle(K.secondary)
                    Text("Tertiary").font(K.sub).foregroundStyle(K.tertiary)
                }
                .foregroundStyle(K.text)

                HStack(spacing: 10) {
                    ForEach([("Ground", K.ground), ("Card", K.card), ("Raised", K.raised), ("Orange", K.orange), ("Likely", K.likely)], id: \.0) { n, c in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 10).fill(c).frame(height: 44)
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(K.hairlineStrong, lineWidth: 0.5))
                            Text(n).font(.system(size: 11)).foregroundStyle(K.secondary)
                        }
                    }
                }

                VStack(spacing: 10) {
                    Button("Watched it") {}.buttonStyle(.pill)
                    Button("Up next") {}.buttonStyle(.greyPill)
                    Button("Not now") {}.buttonStyle(.quiet)
                }

                HStack(spacing: 14) {
                    ForEach([10, 9, 7, 4, 1], id: \.self) { ScoreText(score: $0, size: 20) }
                    Text("you'd likely give it 4★").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.likely)
                }

                HStack(spacing: 12) {
                    ForEach(faces(snap)) { p in
                        VStack(spacing: 4) {
                            CharacterView(p, size: 48)
                            Text(p.handle).font(.system(size: 11)).foregroundStyle(K.secondary)
                        }
                    }
                }

                HStack(spacing: 10) {
                    ForEach((snap?.mine ?? []).prefix(4)) { e in Poster(work: e.work, width: 74) }
                    Poster(work: Work(id: "film:x", kind: .film, title: "A drawn cover"), width: 74)
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("A card").font(K.row).foregroundStyle(K.text)
                    Text("with a hairline under its first row").font(K.sub).foregroundStyle(K.secondary).padding(.bottom, 10)
                    Hairline()
                    Text("and a second row").font(K.sub).foregroundStyle(K.secondary).padding(.top, 10)
                }
                .card()
            }
            .padding(K.gutter)
        }
        .background(K.ground)
    }

    private func faces(_ snap: Snapshot?) -> [Profile] {
        guard let snap else { return [] }
        return [snap.me] + Array(snap.people.values.sorted { $0.handle < $1.handle }.prefix(5))
    }
}
