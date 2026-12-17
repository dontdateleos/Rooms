import SwiftUI
import RoomsKit

// The tabs' first pass: real data through the real models and styles, laid out simply.
// Each is replaced by the full screen in its phase (NATIVE.md): Feed in 3, Home and Lists
// in 4, Library in 5.

// MARK: Home

struct HomeTab: View {
    var snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let now = snap.myNow, let w = now.work ?? snap.work(now.workId) { NowCard(work: w, now: now) }
            if !snap.upNext.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHead("Up next")
                    PosterRow(works: snap.upNext.compactMap { $0.work ?? snap.work($0.workId) })
                }
            }
        }
    }
}

/// what you're on: a big still with the title over it
struct NowCard: View {
    @Environment(AppModel.self) private var model
    var work: Work
    var now: Now

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // the still fills a fixed box; it never decides the card's width
            Color.clear.frame(maxWidth: .infinity).frame(height: 230)
                .overlay { Still(work: work) }.clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text("ON NOW").font(K.caption).tracking(0.6).foregroundStyle(.white.opacity(0.7))
                Text(work.title).font(K.title).foregroundStyle(.white).lineLimit(2)
                if let at = now.at { Text(at).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8)) }
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.open(.title(work)) }
        .padding(.horizontal, K.gutter)
    }
}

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

// MARK: Feed

struct FeedTab: View {
    var snap: Snapshot

    var body: some View {
        LazyVStack(spacing: 12) {
            ForEach(snap.feed.filter { $0.part != true }.prefix(30)) { e in
                EntryCard(entry: e, work: e.work ?? snap.work(e.workId), person: e.profile ?? snap.person(e.userId))
            }
        }
        .padding(.horizontal, K.gutter)
    }
}

/// one person's entry: who, the cover, the score once, what they said
struct EntryCard: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var work: Work?
    var person: Profile?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CharacterView(person, size: 32)
                Text(person?.handle ?? "").font(K.row).foregroundStyle(K.text)
                Spacer()
                Text(Said.ago(entry.createdAt)).font(K.sub).foregroundStyle(K.tertiary)
            }
            HStack(alignment: .top, spacing: 14) {
                Poster(work: work, width: 64)
                    .onTapGesture { if let work { model.open(.title(work)) } }
                VStack(alignment: .leading, spacing: 4) {
                    Text(work?.title ?? "").font(.system(size: 17, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                    Text([work?.kind.label, work?.year].compactMap { $0 }.joined(separator: " · ")).font(K.sub).foregroundStyle(K.secondary)
                    ScoreText(score: entry.score, size: 17).padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            if let note = entry.note, !note.isEmpty {
                Text(note.replacingOccurrences(of: "||", with: "")).font(.system(size: 15)).foregroundStyle(K.text.opacity(0.9))
                    .lineLimit(4)
            }
        }
        .card()
    }
}

// MARK: Lists

struct ListsTab: View {
    var snap: Snapshot

    var body: some View {
        VStack(spacing: 0) {
            ForEach(snap.themeLists) { l in
                ListRow(list: l, works: snap.items(of: l).compactMap { snap.work($0.workId) },
                        owner: snap.person(l.owner), likes: snap.themeLikes.filter { $0.listId == l.id }.count)
                Hairline().padding(.leading, K.gutter + 92)
            }
        }
    }
}

struct ListRow: View {
    var list: ThemeList
    var works: [Work]
    var owner: Profile?
    var likes: Int

    var body: some View {
        HStack(spacing: 16) {
            ZStack(alignment: .leading) {
                ForEach(Array(works.prefix(3).enumerated().reversed()), id: \.offset) { i, w in
                    Poster(work: w, width: 48, radius: 6)
                        .offset(x: CGFloat(i) * 14)
                        .shadow(color: .black.opacity(0.5), radius: 4, x: 2)
                }
            }
            .frame(width: 76, height: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(list.title).font(K.row).foregroundStyle(K.text).lineLimit(2)
                Text([owner.map { "by \($0.handle)" }, "\(works.count) \(works.count == 1 ? "thing" : "things")", likes > 0 ? "♥ \(likes)" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(K.sub).foregroundStyle(K.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .padding(.vertical, 12)
    }
}

// MARK: Library

struct LibraryTab: View {
    var snap: Snapshot
    @State private var view: Shelf = .journal

    enum Shelf: String, CaseIterable { case upNext = "Up next", journal = "Journal", ranked = "Ranked" }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker("", selection: $view) {
                ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, K.gutter)

            switch view {
            case .upNext: PosterGrid(works: snap.upNext.compactMap { $0.work ?? snap.work($0.workId) }, scores: [:])
            case .journal: Journal(entries: snap.mine.filter { $0.part != true })
            case .ranked: Ranked(entries: snap.mine.filter { $0.part != true })
            }
        }
    }
}

struct PosterGrid: View {
    @Environment(AppModel.self) private var model
    var works: [Work]
    var scores: [String: Int]
    private let cols = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
            ForEach(works) { w in
                VStack(alignment: .leading, spacing: 5) {
                    FlexPoster(work: w)
                    if let s = scores[w.id] { ScoreText(score: s, size: 13, colour: K.secondary) }
                }
                .contentShape(Rectangle())
                .onTapGesture { model.open(.title(w)) }
            }
        }
        .padding(.horizontal, K.gutter)
    }
}

/// everything you've logged, by month
struct Journal: View {
    var entries: [Entry]

    var body: some View {
        let months = Dictionary(grouping: entries) { String($0.ratedOn.prefix(7)) }.sorted { $0.key > $1.key }
        LazyVStack(alignment: .leading, spacing: 26) {
            ForEach(months, id: \.key) { m in
                VStack(alignment: .leading, spacing: 12) {
                    SectionHead(title: Said.month(m.key + "-01")) {
                        Text("\(m.value.count)").font(K.sub).foregroundStyle(K.secondary)
                    }
                    PosterGrid(works: m.value.compactMap(\.work), scores: Dictionary(m.value.map { ($0.workId, $0.score) }, uniquingKeysWith: { a, _ in a }))
                }
            }
        }
    }
}

/// your order per kind, highest first until the drag-to-rank arrives
struct Ranked: View {
    var entries: [Entry]
    @State private var kind: Kind = .film

    var body: some View {
        let mine = entries.filter { $0.work?.kind == kind }.sorted { ($0.score, $0.ratedOn) > ($1.score, $1.ratedOn) }
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Kind.allCases, id: \.self) { k in
                        Button(k.plural) { kind = k; Haptics.tap() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(kind == k ? .black : K.text)
                            .padding(.horizontal, 14).frame(height: 32)
                            .background(Capsule().fill(kind == k ? .white : K.raised))
                    }
                }
                .padding(.horizontal, K.gutter)
            }
            .scrollIndicators(.hidden)
            .padding(.bottom, 10)
            ForEach(Array(mine.enumerated()), id: \.element.id) { i, e in
                HStack(spacing: 14) {
                    Text("\(i + 1)").font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(K.secondary).frame(width: 28)
                    Poster(work: e.work, width: 40, radius: 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.work?.title ?? "").font(K.row).foregroundStyle(K.text).lineLimit(1)
                        Text(e.work?.year ?? "").font(K.sub).foregroundStyle(K.secondary)
                    }
                    Spacer()
                    ScoreText(score: e.score, size: 15, colour: K.secondary)
                }
                .padding(.horizontal, K.gutter).padding(.vertical, 8)
                Hairline().padding(.leading, K.gutter + 96)
            }
        }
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
