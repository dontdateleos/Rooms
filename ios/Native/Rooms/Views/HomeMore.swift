import SwiftUI
import RoomsKit

// HOME, the parts that make it worth opening when you're not mid-log: Tonight (one thing
// from Up next to start now), Out this week (new episodes and arrivals on your services)
// and Your month. All from data the app already has.

/// one thing from your Up next to start now, picked by what your people loved and what's on
/// your services, with the reason. Spin is for when it isn't that one (SpinView)
struct TonightCard: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    /// Library opens on whichever shelf it was left on, so this says which
    @AppStorage("shelf") private var shelf = LibraryTab.Shelf.upNext
    @Environment(\.paper) private var paper

    /// the one it leads with, for the page's light
    static func pick(_ snap: Snapshot, _ model: AppModel) -> Tonight.Pick? {
        let picks = Tonight.picks(snap, today: Stamp.today(), on: { model.services.onMine($0).map(Services.name) })
        return picks.isEmpty ? nil : picks[Tonight.start(picks, today: Stamp.today())]
    }

    var body: some View {
        let picks = Tonight.picks(snap, today: Stamp.today(), on: { model.services.onMine($0).map(Services.name) })
        if !picks.isEmpty {
            let p = picks[Tonight.start(picks, today: Stamp.today())]
            VStack(alignment: .leading, spacing: 12) {
                SectionHead(title: "Tonight") {
                    Button { shelf = .upNext; model.tab = .library } label: {
                        HStack(spacing: 3) {
                            Text("All of Up next")
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        }
                        .font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text)
                        .contentShape(Rectangle().inset(by: -10))
                    }
                    .buttonStyle(.plain)
                }
                Group {
                    if Flags.coverLight { big(p, more: picks.count > 1 || !model.popular.isEmpty) }
                    else { card(p, more: picks.count > 1 || !model.popular.isEmpty) }
                }
                    .id(p.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                if !model.services.onMine(p.work.id).isEmpty { JustWatchCredit() }
            }
        }
    }

    /// the cover itself, big, and everything about it under it
    private func big(_ p: Tonight.Pick, more: Bool) -> some View {
        let w = p.work
        return VStack(spacing: 16) {
            VStack(spacing: 4) {
                // this size keeps Start above the tab bar on Home's first screen
                Poster(work: w, width: 132, radius: 9).shadow(color: K.shade(0.5), radius: 22, y: 12)
                    .padding(.bottom, 12)
                HStack(spacing: 6) {
                    if let who = p.who { CharacterView(snap.person(who), size: FaceSize.small) }
                    Text(p.reason).font(.fit(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                Text(w.title).font(K.title).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · "))
                    .font(K.sub).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { model.open(.title(w)) }
            HStack(spacing: 10) {
                Button { Task { await model.startNow(w) } } label: {
                    Label("Start " + w.kind.verbTo + "ing", systemImage: "play.fill").lineLimit(1)
                }
                .buttonStyle(PillButtonStyle(wide: false))
                if more { Button("Spin") { model.open(.spin) }.buttonStyle(GreyPillButtonStyle(wide: false)) }
            }
        }
        .padding(.top, 4)
        .padding(.horizontal, K.gutter)
    }

    private func card(_ p: Tonight.Pick, more: Bool) -> some View {
        let w = p.work
        // plain under a cover in the white look; words on a wide still stay white
        let plain = paper && Stills.shared.url(w) == nil
        return ZStack(alignment: .bottomLeading) {
            if plain { K.card } else {
                Backdrop(work: w, height: 260)
                LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .init(x: 0.5, y: 0.2), endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 14) {
                    if Stills.shared.url(w) == nil {
                        Poster(work: w, width: 84, radius: 4).shadow(color: K.shade(0.5), radius: 12, y: 8)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let who = p.who { CharacterView(snap.person(who), size: FaceSize.small) }
                            Text(p.reason).font(.fit(size: 14, weight: .semibold)).foregroundStyle(plain ? K.text : .white.opacity(0.85)).lineLimit(1)
                        }
                        Text(w.title).font(K.title).tight(28).foregroundStyle(plain ? K.text : .white).lineLimit(2).minimumScaleFactor(0.8)
                        Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · "))
                            .font(K.sub).foregroundStyle(plain ? K.secondary : .white.opacity(0.7))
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
                        Button("Spin") { model.open(.spin) }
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
                if !arrived.isEmpty { JustWatchCredit() }
            }
        }
        .task(id: TVWeek.shows(snap, today: Stamp.today()).map(\.id)) { episodes = await TVWeek.load(snap, catalog: model.catalog) }
    }

    private func tile(_ i: Item) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Poster(work: i.work, width: 112)
                .overlay(alignment: .topLeading) {
                    Text(i.tag).lineLimit(1).minimumScaleFactor(0.7).font(.fit(size: 11, weight: .bold))
                        .foregroundStyle(i.out ? K.onOrange : .white)
                        .padding(.horizontal, 8).frame(height: 20)
                        .background(Capsule().fill(i.out ? K.orange : Color.black.opacity(0.7)))
                        .padding(6)
                }
            Text(i.work.title).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            Text(i.line).font(.fit(size: 12)).foregroundStyle(K.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 112, alignment: .leading)
    }
}

/// Coming out: the most anticipated films, shows and games in the next four months, soonest
/// first, each one tap from Up next (renderWaiting's "Most anticipated · add to Up next")
struct ComingOut: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    /// what Home already shows further up
    var without: Set<String> = []

    var body: some View {
        let list = model.soon.filter { !snap.logged($0.id) && !without.contains($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            if !list.isEmpty {
                SectionHead(title: "Coming out") {
                    Text("most anticipated").font(K.sub).foregroundStyle(K.secondary)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(list) { i in tile(i) }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
        }
        .task { await model.loadSoon() }
    }

    private func tile(_ i: OutSoon.Item) -> some View {
        let on = snap.inUpNext(i.id)
        return VStack(alignment: .leading, spacing: 5) {
            Button { model.open(.title(i.work)) } label: {
                Poster(work: i.work, width: 112)
                    .overlay(alignment: .topLeading) {
                        Text(Said.ahead(i.date)).font(.fit(size: 11, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).frame(height: 20)
                            .background(Capsule().fill(Color.black.opacity(0.7)))
                            .padding(6)
                    }
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottomTrailing) {
                AddCircle(on: on) { Task { await model.setUpNext(i.work, on: !on, quiet: true) } }
            }
            Text(i.work.title).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            Text([i.work.kind.label, i.place].compactMap { $0 }.joined(separator: " · ")).font(.fit(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
        }
        .frame(width: 112, alignment: .leading)
    }
}

/// Your month, as a sheet once, in the first week of the next month: how much you finished,
/// against the month before, a bar a week, your best of it and the mix (the owner's call: not
/// a card on Home)
struct MonthReview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var m: MonthSoFar
    var snap: Snapshot

    /// the month just gone, if it's the first week of a new one and it hasn't been shown
    static func due(_ s: Snapshot, today: String, shown: String) -> MonthSoFar? {
        guard let day = Int(today.dropFirst(8).prefix(2)), day <= 7, key(today) != shown else { return nil }
        return gone(s, today: today)
    }
    /// the month before this one, whatever the day
    static func gone(_ s: Snapshot, today: String) -> MonthSoFar? {
        guard let day = Int(today.dropFirst(8).prefix(2)), let t = Stamp.date(today) else { return nil }
        return MonthSoFar.of(s, today: Stamp.dayString(t.addingTimeInterval(-Double(day) * 86400)))
    }
    /// the month it's for, as AppStorage keeps it
    static func key(_ today: String) -> String {
        guard let day = Int(today.dropFirst(8).prefix(2)), let t = Stamp.date(today) else { return "" }
        return String(Stamp.dayString(t.addingTimeInterval(-Double(day) * 86400)).prefix(7))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your \(m.name)").font(K.display).foregroundStyle(K.text)
                Text("The month you just had").font(K.sub).foregroundStyle(K.secondary)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(m.count)").font(.fit(size: 64, weight: .bold)).foregroundStyle(K.text).monospacedDigit()
                    Text(m.count == 1 ? "thing finished" : "things finished").font(.fit(size: 17, weight: .semibold)).foregroundStyle(K.text)
                    if let a = m.against { Text(a).font(K.sub).foregroundStyle(K.secondary) }
                }
                Spacer(minLength: 12)
                bars(m.weeks)
            }
            if let best = m.best, let w = best.work ?? snap.work(best.workId) {
                Button { dismiss(); model.open(.title(w)) } label: {
                    HStack(spacing: 14) {
                        Poster(work: w, width: 64, radius: 6)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Best of the month").font(K.caption).foregroundStyle(K.secondary)
                            Text(w.title).font(.fit(size: 19, weight: .bold)).foregroundStyle(K.text).lineLimit(2)
                            Text(Score.label(best.score)).font(.fit(size: 17, weight: .bold)).foregroundStyle(K.orangeText)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
                }
                .buttonStyle(.plain)
            }
            if m.mix.count > 1 {
                Text(m.mix.map { Self.count($0.n, $0.kind) }.joined(separator: " · ")).font(K.body).foregroundStyle(K.secondary)
            }
            Button("Done") { dismiss() }.buttonStyle(PillButtonStyle()).padding(.top, 6)
        }
        .padding(K.gutter).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(K.ground)
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .page()
    }

    private func bars(_ weeks: [Int]) -> some View {
        let top = max(weeks.max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { i, n in
                VStack(spacing: 4) {
                    Capsule().fill(n == top && n > 0 ? K.orange : K.two(0xC9C5B9, 0xFFFFFF, 1, 0.32))
                        .frame(width: 14, height: max(6, CGFloat(n) / CGFloat(top) * 56))
                    Text("W\(i + 1)").font(.fit(size: 10, weight: .semibold)).foregroundStyle(K.tertiary)
                }
            }
        }
    }

    static func count(_ n: Int, _ k: Kind) -> String {
        let one: [Kind: String] = [.film: "film", .tv: "show", .book: "book", .game: "game"]
        return "\(n) \(one[k] ?? "")\(n == 1 ? "" : "s")"
    }
}
