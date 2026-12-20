import SwiftUI
import RoomsKit

// HOME, the parts that make it worth opening when you're not mid-log: Tonight (one thing
// from Up next to start now), Out this week (new episodes and arrivals on your services)
// and Your month. All from data the app already has.

/// one thing from your Up next to start now, picked by what your people loved and what's on
/// your services, with the reason; Another goes to the next one
struct TonightCard: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var at = 0

    var body: some View {
        let picks = Tonight.picks(snap, today: Stamp.today(), on: { model.services.onMine($0).map(Services.name) })
        if !picks.isEmpty {
            let p = picks[at % picks.count]
            VStack(alignment: .leading, spacing: 12) {
                SectionHead(title: "Tonight") {
                    Button("All of Up next") { model.tab = .library }
                        .font(K.sub).foregroundStyle(K.secondary).buttonStyle(.plain)
                }
                card(p, more: picks.count > 1)
                    .id(p.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    private func card(_ p: Tonight.Pick, more: Bool) -> some View {
        let w = p.work
        return ZStack(alignment: .bottomLeading) {
            Backdrop(work: w, height: 260)
            LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .init(x: 0.5, y: 0.2), endPoint: .bottom)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 14) {
                    if Stills.shared.url(w) == nil {
                        Poster(work: w, width: 84, radius: 4).shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let who = p.who { CharacterView(snap.person(who), size: FaceSize.small) }
                            Text(p.reason).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                        Text(w.title).font(K.title).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
                        Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · "))
                            .font(K.sub).foregroundStyle(.white.opacity(0.7))
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        Task { await model.startNow(w) }
                    } label: {
                        Label("Start " + w.kind.verbTo + "ing", systemImage: "play.fill").lineLimit(1)
                    }
                    .buttonStyle(PillButtonStyle(wide: false))
                    if more {
                        Button("Another") { withAnimation(.spring(duration: 0.35)) { at += 1 } }
                            .buttonStyle(GreyPillButtonStyle(wide: false))
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.open(.title(w)) }
        .task(id: w.id) { await Stills.shared.fetch(w, catalog: model.catalog, demo: model.service.isDemo) }
        .padding(.horizontal, K.gutter)
    }
}

/// a wide still when there is one, else the cover stood on a blurred copy of itself
struct Backdrop: View {
    var work: Work
    var height: CGFloat
    var body: some View {
        Color.clear.frame(maxWidth: .infinity).frame(height: height)
            .overlay {
                if let still = Stills.shared.url(work) {
                    WebImage(url: still) { Rectangle().fill(K.raised) }
                } else {
                    WebImage(url: work.coverURL) { DrawnCover(work: work) }
                        .scaleEffect(1.6).blur(radius: 30).saturation(1.35).brightness(-0.32)
                }
            }
            .clipped()
    }
}

/// new episodes of your shows and Up next turning up on your services, this week; not there
/// at all when there's nothing
struct OutThisWeek: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var episodes: [TVWeek.Row] = []

    private struct Item: Identifiable {
        var work: Work
        var tag: String
        var line: String
        var out: Bool
        var id: String { work.id + "|" + line }
    }

    var body: some View {
        let news = model.services.news(upNext: Set(snap.upNext.map(\.workId)), logged: { snap.logged($0) })
        let arrived: [Item] = news.compactMap { a in
            snap.work(a.id).map { Item(work: $0, tag: "New", line: "Now on " + Services.name(a.svc), out: true) }
        }
        let items = arrived + episodes.map { Item(work: $0.work, tag: TVWeek.when($0.gap), line: TVWeek.label($0.episode), out: $0.gap <= 0) }
        VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty {
                SectionHead(title: "Out this week") {
                    Text("for you to watch").font(K.sub).foregroundStyle(K.secondary)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { i in
                            Button { model.open(.title(i.work)) } label: { tile(i) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: snap.upNext.count + snap.nows.count) { episodes = await TVWeek.load(snap, catalog: model.catalog) }
    }

    private func tile(_ i: Item) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Poster(work: i.work, width: 112)
                .overlay(alignment: .topLeading) {
                    Text(i.tag).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(i.out ? Color.black : K.text)
                        .padding(.horizontal, 8).frame(height: 20)
                        .background(Capsule().fill(i.out ? Color(hex: 0x7ED4AD) : Color.black.opacity(0.7)))
                        .padding(6)
                }
            Text(i.work.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            Text(i.line).font(.system(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
        }
        .frame(width: 112, alignment: .leading)
    }
}

/// how much you've finished this month, a bar a week, your best of the month, the mix
struct YourMonth: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot

    var body: some View {
        if let m = MonthSoFar.of(snap, today: Stamp.today()) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Your month")
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(m.count)").font(.system(size: 44, weight: .bold)).foregroundStyle(K.text).monospacedDigit()
                            Text("finished in \(m.name)").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text)
                            if let a = m.against { Text(a).font(K.sub).foregroundStyle(K.secondary) }
                        }
                        Spacer(minLength: 12)
                        bars(m.weeks)
                    }
                    if let best = m.best, let w = best.work ?? snap.work(best.workId) {
                        Hairline()
                        Button { model.open(.title(w)) } label: {
                            HStack(spacing: 12) {
                                Poster(work: w, width: 40, radius: 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Best of the month").font(K.caption).foregroundStyle(K.secondary)
                                    Text(w.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(Score.label(best.score)).font(.system(size: 17, weight: .bold)).foregroundStyle(K.orange)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if m.mix.count > 1 {
                        Text(m.mix.map { Self.count($0.n, $0.kind) }.joined(separator: " · "))
                            .font(K.sub).foregroundStyle(K.secondary)
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(K.card))
                .padding(.horizontal, K.gutter)
            }
        }
    }

    private func bars(_ weeks: [Int]) -> some View {
        let top = max(weeks.max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { i, n in
                VStack(spacing: 4) {
                    Capsule().fill(i == weeks.count - 1 ? K.orange : Color.white.opacity(0.32))
                        .frame(width: 14, height: max(6, CGFloat(n) / CGFloat(top) * 56))
                    Text("W\(i + 1)").font(.system(size: 10, weight: .semibold)).foregroundStyle(K.tertiary)
                }
            }
        }
    }

    static func count(_ n: Int, _ k: Kind) -> String {
        let one: [Kind: String] = [.film: "film", .tv: "show", .book: "book", .game: "game"]
        return "\(n) \(one[k] ?? "")\(n == 1 ? "" : "s")"
    }
}
