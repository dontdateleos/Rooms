import SwiftUI
import RoomsKit

struct CreatorRef: Hashable { var name: String; var kind: Kind }

/// A director, showrunner, author or studio: everything they made, newest first, your stars
/// on what you've had and how far through you are. The ones you haven't had are faded, each a
/// tap from Up next.
struct CreatorPage: View {
    @Environment(AppModel.self) private var model
    var ref: CreatorRef
    @State private var works: [Work]?
    @State private var shelf: Shelf = .all
    @State private var unseenFirst = false
    @State private var tries = 0

    enum Shelf: String { case all, films, shows }

    var body: some View {
        let s = model.snapshot
        let all = works ?? []
        let screen = ref.kind == .film || ref.kind == .tv
        let hasFilms = all.contains { $0.kind == .film }, hasShows = all.contains { $0.kind == .tv }
        let shown = shownWorks(all)
        let t = s.map { Creators.tally(all, snap: $0, today: Stamp.today()) } ?? (seen: 0, out: 0)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(ref.name).font(.fit(size: 36, weight: .heavy)).foregroundStyle(K.text)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.top, 54)
                Text(t.out > 0 ? "\(role) · you've \(ref.kind.verb.lowercased()) \(t.seen) of \(t.out)" : role)
                    .font(K.sub).foregroundStyle(K.secondary).padding(.top, 4)
                if t.out > 0 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(K.raised)
                            Capsule().fill(K.orange).frame(width: max(6, g.size.width * CGFloat(t.seen) / CGFloat(t.out)))
                        }
                    }
                    .frame(height: 5).padding(.top, 14)
                }
                if works != nil && !all.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if screen && hasFilms && hasShows {
                                Chip(text: "Films", on: shelf == .films) { shelf = shelf == .films ? .all : .films }
                                Chip(text: "Shows", on: shelf == .shows) { shelf = shelf == .shows ? .all : .shows }
                            }
                            if t.seen > 0 && t.seen < t.out {
                                Chip(text: "Not \(ref.kind.verb.lowercased()) first", on: unseenFirst) { unseenFirst.toggle() }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .padding(.top, 18)
                }
                if works == nil {
                    HeadsLoading().frame(maxWidth: .infinity).padding(.top, 60)
                } else if all.isEmpty {
                    Text("Couldn't find what else they made.").font(K.body).foregroundStyle(K.secondary).padding(.top, 30)
                    Button("Try again") { works = nil; tries += 1 }.buttonStyle(GreyPillButtonStyle(wide: false)).padding(.top, 14)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3), spacing: 14) {
                        ForEach(shown) { w in tile(w) }
                    }
                    .padding(.top, 16)
                    if let line = friendLine(all) {
                        Text(line).font(K.sub).foregroundStyle(K.secondary).padding(.top, 18)
                    }
                }
            }
            .padding(.horizontal, K.gutter).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .task(id: "\(ref.name)|\(tries)") {
            let got = await model.catalog.creator(ref.name, kind: ref.kind)
            // what you've logged by them that the source missed still counts
            var have = Set(got.map(\.id)), extra: [Work] = []
            for e in model.snapshot?.mine ?? [] {
                if let w = e.work ?? model.snapshot?.work(e.workId), !w.isPart, Creators.sameShelf(w.kind, ref.kind),
                   (w.creator ?? "").components(separatedBy: ", ").contains(ref.name), have.insert(w.id).inserted { extra.append(w) }
            }
            works = got + extra
        }
    }

    private var role: String {
        switch ref.kind { case .film: "Director"; case .tv: "Creator"; case .book: "Author"; case .game: "Studio" }
    }

    private func shownWorks(_ all: [Work]) -> [Work] {
        var ws = all
        if shelf == .films { ws = ws.filter { $0.kind == .film } }
        if shelf == .shows { ws = ws.filter { $0.kind == .tv } }
        if unseenFirst, let s = model.snapshot {
            ws = ws.filter { !s.logged($0.id) } + ws.filter { s.logged($0.id) }
        }
        return ws
    }

    private func tile(_ w: Work) -> some View {
        let s = model.snapshot
        let mine = s?.myEntry(w.id)
        let queued = s?.inUpNext(w.id) == true
        let future = (w.release ?? w.year ?? "0") > Stamp.today()
        return NavigationLink(value: w) {
            VStack(alignment: .leading, spacing: 5) {
                FlexPoster(work: w)
                    .opacity(mine == nil ? 0.45 : 1)
                    .overlay(alignment: .bottomLeading) {
                        if let mine {
                            Text(Score.label(mine.score)).font(.fit(size: 12, weight: .heavy)).foregroundStyle(K.orange)
                                .padding(.horizontal, 7).frame(height: 22).background(Capsule().fill(.black.opacity(0.75))).padding(6)
                        } else if future, let y = w.year {
                            Text(y).font(.fit(size: 11, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(.black.opacity(0.7))).padding(6)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if mine == nil {
                            Button { Task { await model.setUpNext(w, on: !queued) } } label: {
                                Image(systemName: queued ? "bookmark.fill" : "plus")
                                    .font(.fit(size: 12, weight: .heavy)).foregroundStyle(queued ? K.onOrange : .black)
                                    .frame(width: 26, height: 26).background(Circle().fill(queued ? K.orange : .white))
                            }
                            .buttonStyle(.plain)
                            .padding(6)
                            .accessibilityLabel(queued ? "In Up next" : "Add to Up next")
                        }
                    }
                Text(w.title).font(.fit(size: 12, weight: .semibold)).foregroundStyle(mine == nil ? K.secondary : K.text).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    /// whoever in your rooms has had the most of these
    private func friendLine(_ all: [Work]) -> String? {
        guard let s = model.snapshot else { return nil }
        let ids = Set(all.map(\.id))
        var had: [String: Set<String>] = [:]
        for e in s.tasteEntries where e.userId != s.me.id && ids.contains(e.workId) { had[e.userId, default: []].insert(e.workId) }
        let count = had.mapValues(\.count)
        guard let best = count.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value >= 2,
              let who = s.person(best.key)?.handle else { return nil }
        return "\(who) has \(ref.kind.verb.lowercased()) \(best.value) of these · tap one to see what they said"
    }
}
