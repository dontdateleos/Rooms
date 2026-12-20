import SwiftUI
import RoomsKit

/// Under the Up next grid: This week on TV, then the next one in a series you've started
/// (paintTvWeek and paintSeriesNext in index.html). Each comes in when it's found, and
/// isn't there at all when there's nothing.
struct UpNextMoreView: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var episodes: [TVWeek.Row] = []
    @State private var adding: String?

    var body: some View {
        let series = SeriesNext.rows(snap, known: SeriesMemory.shared.known)
        let news = model.services.news(upNext: Set(snap.upNext.map(\.workId)), logged: { snap.logged($0) })
        VStack(alignment: .leading, spacing: 26) {
            if !news.isEmpty { headsUp(news) }
            if !episodes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    SectionHead(title: "This week on TV") {
                        Text("\(episodes.count) \(episodes.count == 1 ? "episode" : "episodes")").font(K.sub).foregroundStyle(K.secondary)
                    }
                    ForEach(episodes) { r in
                        Button { model.open(.title(r.work)) } label: { episodeRow(r) }.buttonStyle(.plain)
                    }
                }
            }
            if !series.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    SectionHead("Next in a series you've started")
                    ForEach(series) { r in seriesRow(r) }
                }
            }
        }
        .task(id: snap.upNext.count + snap.mine.count) { await look() }
    }

    /// something you mean to watch turned up on one of your services (arrivedHTML)
    private func headsUp(_ news: [ServiceWatch.Arrival]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHead("Heads up")
            HStack(alignment: .top, spacing: 12) {
                Circle().fill(Color(hex: 0x7ED4AD)).frame(width: 9, height: 9).padding(.top, 6)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(news.prefix(3)) { a in
                        if let w = snap.work(a.id) {
                            Button { model.open(.title(w)) } label: {
                                (Text(w.title).fontWeight(.semibold).underline() + Text(" is now on ") + Text(Services.name(a.svc)).fontWeight(.bold))
                                    .font(.system(size: 15)).foregroundStyle(K.text).multilineTextAlignment(.leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Spacer(minLength: 8)
                Button { withAnimation { model.services.gotIt() } } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(K.secondary)
                        .frame(width: 30, height: 30).background(Circle().fill(K.raised))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Got it")
            }
            .padding(.horizontal, K.gutter).padding(.vertical, 8)
        }
    }

    private func episodeRow(_ r: TVWeek.Row) -> some View {
        HStack(spacing: 14) {
            Poster(work: r.work, width: 44, radius: 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.work.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                Text(TVWeek.label(r.episode)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            let out = r.gap <= 0
            Text(TVWeek.when(r.gap)).font(.system(size: 12, weight: .bold))
                .foregroundStyle(out ? Color.black : K.text)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(out ? Color(hex: 0x7ED4AD) : K.raised))
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func seriesRow(_ r: SeriesNext.Row) -> some View {
        let w = work(r)
        return HStack(spacing: 14) {
            Button { if r.part.id != nil { model.open(.title(w)) } else { model.open(.title(r.from)) } } label: {
                HStack(spacing: 14) {
                    Poster(work: w, width: 44, radius: 6)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.part.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                        Text("\(r.series) · \(r.n) of \(r.of)").font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(adding == r.id ? "…" : "Add") { Task { await add(r) } }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Capsule().fill(.white))
                .buttonStyle(.plain)
                .disabled(adding != nil)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
    }

    /// the part as a work: its own if it's known, else drawn from the series it's in
    private func work(_ r: SeriesNext.Row) -> Work {
        if let id = r.part.id, let w = snap.work(id) { return w }
        return Work(id: r.part.id ?? "series:" + r.part.title, kind: r.from.kind, title: r.part.title, year: r.part.year,
                    cover: r.part.cover, creator: r.from.kind == .book ? r.from.creator : nil)
    }

    /// a part we only know by name is looked up first, the way the web app does
    private func add(_ r: SeriesNext.Row) async {
        adding = r.id
        defer { adding = nil }
        var w = work(r)
        if r.part.id == nil {
            let q = r.from.kind == .book ? "\(r.part.title) \(r.from.creator ?? "")" : r.part.title
            let hits = await model.catalog.search(q.trimmingCharacters(in: .whitespaces), kinds: [r.from.kind]).hits
            guard let hit = hits.first(where: { $0.title.lowercased() == r.part.title.lowercased() }) ?? hits.first else {
                model.say("Couldn't find \(r.part.title) just now"); return
            }
            w = hit
            SeriesMemory.shared.name(r.from.id, part: r.part.title, id: hit.id)
        }
        await model.setUpNext(w, on: true)
    }

    private func look() async {
        episodes = await TVWeek.load(snap, catalog: model.catalog)
        await SeriesMemory.shared.learn(SeriesNext.recent(snap), catalog: model.catalog, all: snap.isDemo)
    }
}

extension TVWeek {
    /// this week's episodes of your shows, each show asked once a day (Up next and Home)
    static func load(_ snap: Snapshot, catalog c: Catalog) async -> [Row] {
        let today = Stamp.today()
        let shows = TVWeek.shows(snap, today: today)
        let pairs = await withTaskGroup(of: (Work, Airing)?.self) { g in
            for w in shows { g.addTask { await AiringMemory.shared.airing(w, catalog: c, today: today).map { (w, $0) } } }
            var out: [(Work, Airing)] = []
            for await p in g { if let p { out.append(p) } }
            return out
        }
        return TVWeek.near(pairs, today: today)
    }
}

/// each show's episodes, asked of TMDB once a day (EP_KEY in index.html)
actor AiringMemory {
    static let shared = AiringMemory()
    private var day = ""
    private var kept: [String: Airing?] = [:]

    func airing(_ w: Work, catalog: Catalog, today: String) async -> Airing? {
        if day != today { day = today; kept = [:] }
        if let k = kept[w.id] { return k }
        let a = await catalog.airing(w)
        // not kept when TMDB didn't answer, so being offline once doesn't hide it all day
        if a != nil { kept[w.id] = a }
        return a
    }
}

/// the series of things you've finished, kept on the phone so each is asked once, and a few
/// new ones each time (seriesKnown and seriesOf in index.html)
@MainActor @Observable final class SeriesMemory {
    static let shared = SeriesMemory()
    private(set) var known: [String: Series] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var busy = false
    private static let key = "seriesKnown"

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let k = try? JSONDecoder().decode([String: Series?].self, from: d) {
            known = k.compactMapValues { $0 }
            asked = Set(k.keys)
        }
    }

    /// up to four new ones a time, from the last twelve you finished (the demo knows them all)
    func learn(_ recent: [Work], catalog: Catalog, all: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var n = 0
        for w in recent.prefix(all ? recent.count : 12) where !asked.contains(w.id) {
            asked.insert(w.id)
            if let s = await catalog.series(w) { known[w.id] = s }
            n += 1
            if n >= 4 && !all { break }
        }
        if n > 0 && !all { save() }
    }

    /// a part found by name keeps its id, so it isn't looked up again
    func name(_ workId: String, part: String, id: String) {
        guard var s = known[workId] else { return }
        s.parts = s.parts.map { p in var p = p; if p.title == part && p.id == nil { p.id = id }; return p }
        known[workId] = s
        save()
    }

    private func save() {
        var all: [String: Series?] = [:]
        for id in asked { all[id] = known[id] }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}
