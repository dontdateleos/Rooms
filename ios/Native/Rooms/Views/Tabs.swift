import SwiftUI
import RoomsKit

// You, still the first pass. Home is in HomeTab.swift, Lists in ListsTab.swift, the Feed
// in FeedTab.swift, Library in LibraryTab.swift.

struct PosterRow: View {
    @Environment(AppModel.self) private var model
    var works: [Work]
    var width: CGFloat = 108

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(works) { w in
                    VStack(alignment: .leading, spacing: 6) {
                        Poster(work: w, width: width)
                        Text(w.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                        Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    .frame(width: width)
                    .contentShape(Rectangle())
                    .onTapGesture { model.open(.title(w)) }
                }
            }
            .padding(.horizontal, K.gutter)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: You

struct YouView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snap = model.snapshot
        let mine = (snap?.mine ?? []).filter { $0.part != true }
        ScrollView {
            VStack(spacing: 0) {
                CharacterView(model.me, size: 120).padding(.top, 36)
                Text(model.me?.handle ?? "").font(K.title).foregroundStyle(K.text).padding(.top, 14)
                if let bio = model.me?.bio, !bio.isEmpty {
                    Text(bio).font(K.body).foregroundStyle(K.secondary).padding(.top, 4)
                }
                HStack(spacing: 0) {
                    ForEach(Kind.allCases, id: \.self) { k in
                        VStack(spacing: 2) {
                            Text("\(mine.filter { $0.work?.kind == k }.count)").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                            Text(k.plural).font(K.sub).foregroundStyle(K.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .card(padding: 16)
                .padding(.horizontal, K.gutter).padding(.top, 26)

                VStack(spacing: 0) {
                    YouRow(title: "Following", value: "\(snap?.follows.count ?? 0)")
                    Hairline().padding(.leading, 16)
                    YouRow(title: "Rooms", value: snap?.rooms.map(\.name).joined(separator: ", ") ?? "")
                    Hairline().padding(.leading, 16)
                    YouRow(title: "Up next", value: "\(snap?.upNext.count ?? 0)")
                }
                .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
                .padding(.horizontal, K.gutter).padding(.top, 14)

                Button("Sign out") { Task { await model.signOut() } }
                    .buttonStyle(.greyPill).padding(.horizontal, K.gutter).padding(.top, 28)
                if model.service.isDemo {
                    Text("This is the demo. Nothing here is real or leaves the phone.").font(K.sub).foregroundStyle(K.tertiary).padding(.top, 12)
                }
            }
            .padding(.bottom, 30)
        }
        .background(K.ground)
    }
}

struct YouRow: View {
    var title: String
    var value: String
    var body: some View {
        HStack {
            Text(title).font(K.body).foregroundStyle(K.text)
            Spacer()
            Text(value).font(K.body).foregroundStyle(K.secondary).lineLimit(1)
        }
        .padding(.horizontal, 16).frame(minHeight: 48)
    }
}
