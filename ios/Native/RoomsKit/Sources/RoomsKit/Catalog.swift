import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where titles come from: TMDB (films and shows), Open Library (books) and IGDB (games),
/// all through the worker. The demo has its own, offline (DemoCatalog).
public protocol Catalog: Sendable {
    /// one search over the kinds asked for; what came back from each, and which failed
    func search(_ term: String, kinds: [Kind]) async -> SearchResult
    /// the full work: credits, genres, plot, still (DETAIL in index.html)
    func detail(_ hit: Work) async -> Work
    func seasons(showId: String) async -> [Work]
    func episodes(seasonId: String) async -> [Work]
    func watch(_ w: Work, region: String) async -> WatchOptions?
    /// more like this, same kind (similarTo)
    func similar(_ w: Work) async -> [Work]
    /// the film's collection, the game's series, the book's series
    /// throws when nobody answered, which isn't the same as there being no series
    func findSeries(_ w: Work) async throws -> Series?
    /// a wide still for a title that came without one ("" for none)
    func backdrop(_ w: Work) async -> String?
    /// a show's last and next episodes (next_episode_to_air in TMDB)
    func airing(_ w: Work) async -> Airing?

    /// popular this week, beyond your people (popularNow)
    func popular() async -> [Work]
    /// what nearly everyone's seen, read or played, a dozen of each kind
    func famous() async -> [Work]
    /// coming out in the next four months, the most anticipated first picked (renderWaiting)
    func soon(kinds: Set<Kind>) async -> [OutSoon.Item]
    /// everything a director, showrunner, author or studio made, newest first (creatorWorks)
    func creator(_ name: String, kind: Kind) async -> [Work]
    /// the best rated films or shows of a year; nil when it couldn't be looked up
    func best(of year: Int, kind: Kind) async -> [Work]?
}

extension Catalog {
    public func series(_ w: Work) async -> Series? { try? await findSeries(w) }
    public func backdrop(_ w: Work) async -> String? { nil }
    public func creator(_ name: String, kind: Kind) async -> [Work] { [] }
    public func best(of year: Int, kind: Kind) async -> [Work]? { [] }
}

/// a show's latest episode out and the one coming, as TMDB has them
public struct Airing: Sendable, Equatable {
    public struct Episode: Sendable, Equatable, Hashable {
        public var season: Int
        public var number: Int
        public var air: String
        public var name: String
        public init(season: Int, number: Int, air: String, name: String) { self.season = season; self.number = number; self.air = air; self.name = name }
    }
    public var last: Episode?
    public var next: Episode?
    public init(last: Episode?, next: Episode?) { self.last = last; self.next = next }

    /// from tv/{id}, or the demo's meta.next_ep ({s, e, air, name})
    public static func parse(_ d: JSONValue?, last lk: String, next nk: String, s: String, e: String, air: String) -> Airing? {
        guard let d else { return nil }
        func ep(_ x: JSONValue?) -> Episode? {
            guard let x, let a = x[air]?.string, !a.isEmpty, let sn = x[s]?.int, let en = x[e]?.int else { return nil }
            return Episode(season: sn, number: en, air: a, name: x["name"]?.string ?? "")
        }
        return Airing(last: ep(d[lk]), next: ep(d[nk]))
    }
}

public struct SearchResult: Sendable {
    public var hits: [Work] = []
    /// "Directed by Michael Mann", and what they made
    public var person: (label: String, hits: [Work])?
    public var failed: [Kind] = []
    public init(hits: [Work] = [], person: (label: String, hits: [Work])? = nil, failed: [Kind] = []) {
        self.hits = hits; self.person = person; self.failed = failed
    }
}

public struct WatchOptions: Sendable, Equatable {
    public struct Service: Sendable, Equatable, Hashable { public var name: String; public var logo: URL? }
    public var region: String
    public var link: URL?
    /// included with a subscription
    public var included: [Service]
    /// rent or buy, the same shrug to somebody deciding what to watch tonight
    public var paid: [Service]
}

public struct Series: Sendable, Equatable, Hashable, Codable {
    public struct Part: Sendable, Equatable, Hashable, Codable { public var id: String?; public var title: String; public var year: String?; public var cover: String? }
    public var name: String
    public var parts: [Part]
}

// MARK: parsing what the sources send (pure, so it's tested)

public enum Sources {
    static func tmdbImage(_ p: JSONValue?, size: String = "w342") -> String? {
        guard let s = p?.string, !s.isEmpty else { return nil }
        return "https://image.tmdb.org/t/p/\(size)\(s)"
    }
    static func igdbCover(_ x: JSONValue?) -> String? {
        guard let id = x?["cover"]?["image_id"]?.string else { return nil }
        return "https://images.igdb.com/igdb/image/upload/t_cover_big/\(id).jpg"
    }
    static func year(fromUnix v: JSONValue?) -> String? {
        guard let t = v?.int, t != 0, abs(t) < 10_000_000_000 else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        return String(c.component(.year, from: Date(timeIntervalSince1970: TimeInterval(t))))
    }

    /// the day it came out, "2026-12-17"
    static func day(fromUnix v: JSONValue?) -> String? {
        guard let t = v?.int, t != 0, abs(t) < 10_000_000_000 else { return nil }
        return String(Stamp.iso(Date(timeIntervalSince1970: TimeInterval(t))).prefix(10))
    }

    /// the exact title first, then the better known, then the source's own order (`known`)
    public static func known(_ rows: [JSONValue], term: String, title: (JSONValue) -> String?, weight: (JSONValue) -> Double) -> [JSONValue] {
        let want = term.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.enumerated().sorted { a, b in
            let ea = (title(a.element) ?? "").lowercased() == want, eb = (title(b.element) ?? "").lowercased() == want
            if ea != eb { return ea }
            let d = weight(b.element) - weight(a.element)
            if d != 0 { return d < 0 }
            return a.offset < b.offset
        }.map(\.element)
    }

    public static func films(_ d: JSONValue, term: String) -> [Work] {
        known(d["results"]?.array ?? [], term: term, title: { $0["title"]?.string }, weight: { Double($0["popularity"]?.string ?? "") ?? 0 })
            .prefix(6).compactMap { r in
                guard let id = r["id"]?.int, let t = r["title"]?.string else { return nil }
                var w = Work(id: "film:\(id)", kind: .film, title: t, year: (r["release_date"]?.string).map { String($0.prefix(4)) }, cover: tmdbImage(r["poster_path"]))
                if let rd = r["release_date"]?.string, !rd.isEmpty { w.release = rd }
                return w
            }
    }

    public static func shows(_ d: JSONValue, term: String) -> [Work] {
        known(d["results"]?.array ?? [], term: term, title: { $0["name"]?.string }, weight: { Double($0["popularity"]?.string ?? "") ?? 0 })
            .prefix(6).compactMap { r in
                guard let id = r["id"]?.int, let t = r["name"]?.string else { return nil }
                var w = Work(id: "tv:\(id)", kind: .tv, title: t, year: (r["first_air_date"]?.string).map { String($0.prefix(4)) }, cover: tmdbImage(r["poster_path"]))
                if let d = r["first_air_date"]?.string, !d.isEmpty { w.release = d }
                return w
            }
    }

    public static func books(_ d: JSONValue, term: String) -> [Work] {
        known(d["docs"]?.array ?? [], term: term, title: { $0["title"]?.string }, weight: { Double($0["edition_count"]?.int ?? 0) })
            .prefix(6).compactMap { b in
                guard let key = b["key"]?.string, let t = b["title"]?.string else { return nil }
                var w = Work(id: "book:" + key.replacingOccurrences(of: "/works/", with: ""), kind: .book, title: t,
                             year: b["first_publish_year"]?.string, creator: b["author_name"]?.strings.first)
                if let c = b["cover_i"]?.int { w.cover = "https://covers.openlibrary.org/b/id/\(c)-M.jpg" }
                w.length = b["number_of_pages_median"]?.int
                return w
            }
    }

    public static func games(_ g: JSONValue, term: String) -> [Work] {
        known(g.array ?? [], term: term, title: { $0["name"]?.string }, weight: { Double($0["total_rating_count"]?.int ?? 0) })
            .prefix(6).compactMap(game)
    }

    static func game(_ x: JSONValue) -> Work? {
        guard let id = x["id"]?.int, let t = x["name"]?.string else { return nil }
        var w = Work(id: "game:\(id)", kind: .game, title: t, year: year(fromUnix: x["first_release_date"]), cover: igdbCover(x),
                     creator: x["involved_companies"]?.array?.first?["company"]?["name"]?.string)
        w.release = day(fromUnix: x["first_release_date"])
        return w
    }

    static func crewName(_ credits: JSONValue?, _ jobs: String...) -> String {
        let crew = credits?["crew"]?.array ?? []
        var names: [String] = []
        for c in crew where jobs.contains(c["job"]?.string ?? "") { if let n = c["name"]?.string, !names.contains(n) { names.append(n) } }
        return names.prefix(3).joined(separator: ", ")
    }
    static func cast(_ credits: JSONValue?) -> String {
        (credits?["cast"]?.array ?? []).prefix(4).compactMap { $0["name"]?.string }.joined(separator: ", ")
    }
    static func obj(_ pairs: [(String, String)]) -> JSONValue {
        .object(Dictionary(pairs.filter { !$0.1.isEmpty }.map { ($0.0, JSONValue.string($0.1)) }, uniquingKeysWith: { a, _ in a }))
    }

    /// movie/{id}?append_to_response=credits, laid over the search hit
    public static func filmDetail(_ d: JSONValue, over hit: Work) -> Work {
        var w = hit
        let cr = d["credits"]
        if let p = tmdbImage(d["poster_path"]) { w.cover = p }
        let director = crewName(cr, "Director")
        if !director.isEmpty { w.creator = director }
        if let rt = d["runtime"]?.int, rt > 0 { w.length = rt }
        if let rd = d["release_date"]?.string, !rd.isEmpty { w.release = rd; if w.year == nil || w.year == "" { w.year = String(rd.prefix(4)) } }
        w.meta = .object(["genres": .array((d["genres"]?.array ?? []).compactMap { $0["name"] }), "overview": .string(d["overview"]?.string ?? ""),
                          "backdrop": .string(d["backdrop_path"]?.string ?? "")])
        w.credits = obj([("director", director), ("writer", crewName(cr, "Screenplay", "Writer", "Story")), ("dp", crewName(cr, "Director of Photography")),
                         ("editor", crewName(cr, "Editor")), ("composer", crewName(cr, "Original Music Composer")), ("design", crewName(cr, "Production Design")),
                         ("cast", cast(cr))])
        return w
    }

    /// tv/{id}?append_to_response=credits
    public static func showDetail(_ d: JSONValue, over hit: Work) -> Work {
        var w = hit
        let cr = d["credits"]
        let made = (d["created_by"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
        if let p = tmdbImage(d["poster_path"]) { w.cover = p }
        if !made.isEmpty { w.creator = made }
        if let n = d["number_of_episodes"]?.int, n > 0 { w.length = n }
        if let a = d["first_air_date"]?.string, !a.isEmpty { w.release = a }
        w.meta = .object(["genres": .array((d["genres"]?.array ?? []).compactMap { $0["name"] }), "overview": .string(d["overview"]?.string ?? ""),
                          "backdrop": .string(d["backdrop_path"]?.string ?? "")])
        w.credits = obj([("creator", made), ("writer", made), ("director", crewName(cr, "Director")), ("dp", crewName(cr, "Director of Photography")),
                         ("composer", crewName(cr, "Original Music Composer")), ("cast", cast(cr))])
        return w
    }

    /// /works/{id}.json
    public static func bookDetail(_ d: JSONValue, over hit: Work) -> Work {
        var w = hit
        let about = d["description"]?.string ?? d["description"]?["value"]?.string ?? ""
        w.meta = .object(["genres": .array((d["subjects"]?.array ?? []).prefix(4).map { $0 }), "overview": .string(about)])
        if let a = hit.creator, !a.isEmpty { w.credits = obj([("author", a)]) }
        return w
    }

    /// games where id = …; fields summary, genres, themes, companies
    public static func gameDetail(_ g: JSONValue, over hit: Work) -> Work {
        var w = hit
        guard let x = g.array?.first else { return w }
        let cos = x["involved_companies"]?.array ?? []
        let dev = cos.first { $0["developer"]?.bool == true }?["company"]?["name"]?.string ?? cos.first?["company"]?["name"]?.string ?? ""
        var genres: [String] = []
        for n in (x["genres"]?.array ?? []) + (x["themes"]?.array ?? []) { if let s = n["name"]?.string, !genres.contains(s) { genres.append(s) } }
        if !dev.isEmpty { w.creator = dev }
        if let d = day(fromUnix: x["first_release_date"]) { w.release = d }
        w.meta = .object(["genres": .array(genres.map { .string($0) }), "overview": .string(x["summary"]?.string ?? "")])
        w.credits = obj([("studio", dev)])
        return w
    }

    /// a game's still: its own artwork if it has some, else its first screenshot ("" for none)
    public static func gameStill(_ g: JSONValue) -> String {
        let x = g.array?.first
        let pick = x?["artworks"]?.array?.first?["image_id"]?.string ?? x?["screenshots"]?.array?.first?["image_id"]?.string
        return pick.map { "https://images.igdb.com/igdb/image/upload/t_screenshot_big/\($0).jpg" } ?? ""
    }

    /// tv/{id}: its seasons, specials left out
    public static func seasons(_ d: JSONValue, showId: String) -> [Work] {
        (d["seasons"]?.array ?? []).compactMap { x in
            guard let n = x["season_number"]?.int, n > 0 else { return nil }
            var w = Work(id: "\(showId):s\(n)", kind: .tv, title: x["name"]?.string ?? "Season \(n)",
                         year: (x["air_date"]?.string).map { String($0.prefix(4)) }, cover: tmdbImage(x["poster_path"]))
            w.parentId = showId; w.length = x["episode_count"]?.int; w.release = x["air_date"]?.string
            w.meta = .object(["overview": .string(x["overview"]?.string ?? "")])
            return w
        }
    }

    /// tv/{id}/season/{n}
    public static func episodes(_ d: JSONValue, seasonId: String) -> [Work] {
        guard let p = PartID(seasonId) else { return [] }
        return (d["episodes"]?.array ?? []).compactMap { x in
            guard let n = x["episode_number"]?.int else { return nil }
            var w = Work(id: "\(p.show):s\(p.season)e\(n)", kind: .tv, title: x["name"]?.string ?? "Episode \(n)",
                         year: (x["air_date"]?.string).map { String($0.prefix(4)) }, cover: tmdbImage(x["still_path"]))
            w.parentId = seasonId; w.length = x["runtime"]?.int; w.release = x["air_date"]?.string
            w.meta = .object(["overview": .string(x["overview"]?.string ?? "")])
            return w
        }
    }

    /// …/watch/providers for one region
    public static func watch(_ r: JSONValue, region: String) -> WatchOptions {
        let here = r["results"]?[region]
        func list(_ k: String) -> [WatchOptions.Service] {
            (here?[k]?.array ?? []).compactMap { p in
                p["provider_name"]?.string.map { WatchOptions.Service(name: $0, logo: tmdbImage(p["logo_path"], size: "w92").flatMap(URL.init(string:))) }
            }
        }
        var seen = Set<String>(), paid: [WatchOptions.Service] = []
        for p in list("rent") + list("buy") where !seen.contains(p.name) { seen.insert(p.name); paid.append(p) }
        return WatchOptions(region: region, link: here?["link"]?.string.flatMap(URL.init(string:)), included: list("flatrate"), paid: paid)
    }

    /// {movie|tv}/{id}/recommendations
    public static func recommendations(_ d: JSONValue, kind: Kind) -> [Work] {
        (d["results"]?.array ?? []).prefix(12).compactMap { r in
            guard let id = r["id"]?.int, let t = r["title"]?.string ?? r["name"]?.string else { return nil }
            let date = r["release_date"]?.string ?? r["first_air_date"]?.string ?? ""
            var w = Work(id: "\(kind.rawValue):\(id)", kind: kind, title: t, year: date.isEmpty ? nil : String(date.prefix(4)), cover: tmdbImage(r["poster_path"]))
            if !date.isEmpty { w.release = date }
            return w
        }
    }

    /// person/{id}/combined_credits: what they directed, else wrote, else were in, newest first
    public static func personWorks(_ cr: JSONValue, name: String, kinds: [Kind]) -> (label: String, hits: [Work])? {
        var seen = Set<String>()
        func row(_ r: JSONValue) -> (Work, String)? {
            let kind: Kind = r["media_type"]?.string == "tv" ? .tv : .film
            guard let id = r["id"]?.int, let t = r["title"]?.string ?? r["name"]?.string else { return nil }
            let wid = "\(kind.rawValue):\(id)"
            guard !seen.contains(wid) else { return nil }
            seen.insert(wid)
            let date = r["release_date"]?.string ?? r["first_air_date"]?.string ?? ""
            var w = Work(id: wid, kind: kind, title: t, year: date.isEmpty ? nil : String(date.prefix(4)), cover: tmdbImage(r["poster_path"]), creator: name)
            if !date.isEmpty { w.release = date }
            return (w, date)
        }
        let crew = cr["crew"]?.array ?? []
        func pick(_ jobs: [String]) -> [(Work, String)] { crew.filter { jobs.contains($0["job"]?.string ?? "") }.compactMap(row) }
        let directed = pick(["Director"])
        let wrote = directed.isEmpty ? pick(["Creator", "Writer", "Screenplay"]) : []
        let body = !directed.isEmpty ? directed : !wrote.isEmpty ? wrote : (cr["cast"]?.array ?? []).compactMap(row)
        let rows = body.sorted { $0.1 > $1.1 }.map(\.0).filter { kinds.contains($0.kind) }.prefix(8)
        guard !rows.isEmpty else { return nil }
        let role = !directed.isEmpty ? "Directed by" : !wrote.isEmpty ? "Written by" : "With"
        return ("\(role) \(name)", Array(rows))
    }

    /// whether a person search landed on the name asked for, not just a substring of it
    public static func named(_ found: String, asked: String) -> Bool {
        let nm = found.lowercased(), want = asked.lowercased().trimmingCharacters(in: .whitespaces)
        let parts = nm.split(separator: " ").map(String.init), bits = want.split(separator: " ").map(String.init)
        return nm == want || want.contains(nm) || (!bits.isEmpty && bits.allSatisfy { parts.contains($0) })
    }

    /// Wikidata's rows for a book's series, the biggest sensible one, in order
    public static func bookSeries(_ d: JSONValue, work w: Work) -> Series? {
        struct P { var title: String; var ord: Double?; var year: String; var ol: String }
        var by: [String: (name: String, order: [String], parts: [String: P])] = [:]
        for b in d["results"]?["bindings"]?.array ?? [] {
            guard let sid = b["series"]?["value"]?.string, let pid = b["part"]?["value"]?.string else { continue }
            var g = by[sid] ?? (b["seriesLabel"]?["value"]?.string ?? "", [], [:])
            var p = g.parts[pid] ?? P(title: b["partLabel"]?["value"]?.string ?? "", ord: nil, year: "", ol: "")
            if g.parts[pid] == nil { g.order.append(pid) }
            if let o = b["ord"]?["value"]?.string.flatMap(Double.init) { p.ord = o }
            let y = String((b["date"]?["value"]?.string ?? "").prefix(4))
            if !y.isEmpty && (p.year.isEmpty || y < p.year) { p.year = y }
            if let ol = b["ol"]?["value"]?.string { p.ol = ol }
            g.parts[pid] = p; by[sid] = g
        }
        let groups = by.values.map { g in (name: g.name, list: g.order.compactMap { g.parts[$0] }.filter { !$0.title.isEmpty && $0.title.range(of: #"^Q\d+$"#, options: .regularExpression) == nil }) }
            .filter { (2...40).contains($0.list.count) }.sorted { $0.list.count > $1.list.count }
        guard let g = groups.first else { return nil }
        let list = g.list.sorted { a, b in
            let oa = a.ord ?? 999, ob = b.ord ?? 999
            if oa != ob { return oa < ob }
            return (a.year.isEmpty ? "9999" : a.year) < (b.year.isEmpty ? "9999" : b.year)
        }
        let name = g.name.replacingOccurrences(of: #"\s+(series|trilogy|saga|sequence|cycle)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        var parts = list.map { Series.Part(id: $0.ol.isEmpty ? nil : "book:" + $0.ol, title: $0.title, year: $0.year.isEmpty ? nil : $0.year, cover: nil) }
        for i in parts.indices where parts[i].id == nil && parts[i].title.lowercased() == w.title.lowercased() { parts[i].id = w.id }
        return Series(name: name.isEmpty ? g.name : name, parts: parts)
    }

    /// IGDB's collections and franchises for a game: the smallest that holds 2 to 30 games
    public static func gameSeries(_ g: JSONValue) -> Series? {
        guard let x = g.array?.first else { return nil }
        typealias Group = (name: String, games: [JSONValue])
        let all: [JSONValue] = (x["collections"]?.array ?? []) + (x["franchises"]?.array ?? [])
        var groups: [Group] = []
        for c in all {
            let games: [JSONValue] = (c["games"]?.array ?? []).filter { $0["version_parent"] == nil && $0["first_release_date"]?.int != nil }
            if (2...30).contains(games.count) { groups.append((c["name"]?.string ?? "", games)) }
        }
        guard let c = groups.min(by: { $0.games.count < $1.games.count }) else { return nil }
        let gs = c.games.sorted { ($0["first_release_date"]?.int ?? 0) < ($1["first_release_date"]?.int ?? 0) }
        var parts: [Series.Part] = []
        for x in gs {
            guard let id = x["id"]?.int else { continue }
            parts.append(Series.Part(id: "game:\(id)", title: x["name"]?.string ?? "", year: year(fromUnix: x["first_release_date"]), cover: igdbCover(x)))
        }
        return Series(name: c.name, parts: parts)
    }

    static let bookNoise = try! NSRegularExpression(pattern: "^(fiction|fiction, general|accessible book|protected daisy|in library|large type books|open library staff picks|literature|novel|english fiction|american fiction|nyt:|new york times|reading level|long now manual)", options: .caseInsensitive)
    public static func isBookNoise(_ s: String) -> Bool { bookNoise.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
}

// MARK: the real one

public struct WorkerCatalog: Catalog {
    public let worker: WorkerClient
    public init(worker: WorkerClient = WorkerClient()) { self.worker = worker }

    static let bookFields = "key,title,author_name,first_publish_year,cover_i,number_of_pages_median,edition_count"

    public func search(_ term: String, kinds: [Kind]) async -> SearchResult {
        let t = term.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return SearchResult() }
        async let person = kinds.contains(.film) || kinds.contains(.tv) ? byPerson(t, kinds: kinds) : nil
        var got: [Kind: [Work]] = [:], failed: [Kind] = []
        await withTaskGroup(of: (Kind, [Work]?).self) { g in
            for k in kinds { g.addTask { (k, try? await self.source(k, t)) } }
            for await (k, r) in g { if let r { got[k] = r } else { failed.append(k) } }
        }
        let hits = kinds.flatMap { got[$0] ?? [] }
        let p = await person
        let byThem = p.map { ($0.label, $0.hits.filter { h in !hits.contains { $0.id == h.id } }) }
        return SearchResult(hits: hits, person: (byThem?.1.isEmpty ?? true) ? nil : byThem, failed: failed)
    }

    func source(_ k: Kind, _ t: String) async throws -> [Work] {
        switch k {
        case .film: return Sources.films(try await worker.tmdb("search/movie", ["query": t, "include_adult": "false"]), term: t)
        case .tv: return Sources.shows(try await worker.tmdb("search/tv", ["query": t, "include_adult": "false"]), term: t)
        case .book: return Sources.books(try await worker.openLibrary("/search.json", ["q": t, "limit": "12", "fields": Self.bookFields]), term: t)
        case .game:
            let q = "search \"\(t.replacingOccurrences(of: "\"", with: ""))\"; fields name,first_release_date,cover.image_id,involved_companies.company.name,total_rating_count; limit 12;"
            return Sources.games(try await worker.igdb("games", body: q), term: t)
        }
    }

    func byPerson(_ term: String, kinds: [Kind]) async -> (label: String, hits: [Work])? {
        guard term.count >= 3, let d = try? await worker.tmdb("search/person", ["query": term, "include_adult": "false"]),
              let who = d["results"]?.array?.first, let name = who["name"]?.string, let id = who["id"]?.int,
              Sources.named(name, asked: term),
              let cr = try? await worker.tmdb("person/\(id)/combined_credits") else { return nil }
        return Sources.personWorks(cr, name: name, kinds: kinds)
    }

    public func creator(_ name: String, kind: Kind) async -> [Work] {
        switch kind {
        case .film, .tv:
            guard let d = try? await worker.tmdb("search/person", ["query": name, "include_adult": "false"]),
                  let who = d["results"]?.array?.first(where: { $0["name"]?.string?.lowercased() == name.lowercased() }),
                  let id = who["id"]?.int, let cr = try? await worker.tmdb("person/\(id)/combined_credits") else { return [] }
            return Creators.screen(cr, name: name)
        case .book:
            guard let d = try? await worker.openLibrary("/search.json", ["author": name, "limit": "60", "sort": "editions", "fields": Self.bookFields]) else { return [] }
            return Creators.books(d, name: name)
        case .game:
            let n = name.replacingOccurrences(of: "\"", with: "")
            guard let g = try? await worker.igdb("games", body: "where involved_companies.company.name = \"\(n)\" & version_parent = null; fields name,first_release_date,cover.image_id; sort first_release_date desc; limit 60;") else { return [] }
            return Creators.games(g, name: name)
        }
    }

    public func best(of year: Int, kind: Kind) async -> [Work]? {
        guard ByYear.canFind(kind) else { return [] }
        // enough votes that a handful of tens can't lead: fewer for old years and this one
        let now = Int(Stamp.today().prefix(4)) ?? year
        let film = kind == .film
        let votes: Int = year >= now ? (film ? 500 : 100) : year >= 1990 ? (film ? 3000 : 500) : year >= 1970 ? (film ? 1000 : 100) : (film ? 150 : 40)
        let q = ["sort_by": "vote_average.desc", "vote_count.gte": String(votes), "include_adult": "false", "page": "1",
                 film ? "primary_release_year" : "first_air_date_year": String(year)]
        guard let d = try? await worker.tmdb(film ? "discover/movie" : "discover/tv", q) else { return nil }
        return OutSoon.screen(d, kind: kind).map { var w = $0.work; w.release = $0.date; return w }.filter { $0.cover != nil }
    }

    public func popular() async -> [Work] {
        async let screen = try? await worker.tmdb("trending/all/week")
        async let books = try? await worker.openLibrary("/trending/weekly.json", ["limit": "12"])
        let t = Int(Date().timeIntervalSince1970)
        async let games = try? await worker.igdb("games", body: "where first_release_date > \(t) & first_release_date < \(t + 120 * 86400) & hypes > 20; sort hypes desc; fields name,first_release_date,cover.image_id; limit 8;")
        let sc = (await screen).map(Popular.screen) ?? []
        let bk = (await books).map(Popular.books) ?? []
        var gm: [Work] = []
        for x in (await games)?.array ?? [] {
            guard var w = Sources.game(x), w.cover != nil else { continue }
            if let s = x["first_release_date"]?.int { w.release = String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(s))).prefix(10)) }
            gm.append(w)
        }
        return Popular.deal([sc.filter { $0.kind == .film }, sc.filter { $0.kind == .tv }, bk, gm])
    }

    public func famous() async -> [Work] {
        async let films = try? await worker.tmdb("discover/movie", ["sort_by": "vote_count.desc", "include_adult": "false", "page": "1"])
        async let shows = try? await worker.tmdb("discover/tv", ["sort_by": "vote_count.desc", "page": "1"])
        async let books = try? await worker.openLibrary("/search.json", ["q": "ratings_count:[500 TO *]", "sort": "already_read", "limit": "16",
                                                                         "fields": "key,title,cover_i,author_name,first_publish_year"])
        async let games = try? await worker.igdb("games", body: "where total_rating_count > 1000 & version_parent = null; sort total_rating_count desc; fields name,first_release_date,cover.image_id; limit 14;")
        let fs = (await films).map { Popular.screen($0, kind: .film) } ?? []
        let ss = (await shows).map { Popular.screen($0, kind: .tv) } ?? []
        let bs = (await books).map(Popular.books) ?? []
        let gs = ((await games)?.array ?? []).compactMap(Sources.game).filter { $0.cover != nil }
        return [fs, ss, bs, gs].flatMap { $0.prefix(12) }
    }

    public func soon(kinds: Set<Kind>) async -> [OutSoon.Item] {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let now = f.string(from: Date()), until = f.string(from: Date().addingTimeInterval(Double(OutSoon.days) * 86400))
        let t = Int(Date().timeIntervalSince1970)
        async let films = try? await worker.tmdb("discover/movie", ["region": "AU", "release_date.gte": now, "release_date.lte": until,
                                                                    "with_release_type": "2|3", "sort_by": "popularity.desc", "include_adult": "false", "page": "1"])
        async let shows = try? await worker.tmdb("discover/tv", ["first_air_date.gte": now, "first_air_date.lte": until, "sort_by": "popularity.desc", "page": "1"])
        async let games = try? await worker.igdb("games", body: "where first_release_date > \(t) & first_release_date < \(t + OutSoon.days * 86400) & hypes > 20; sort hypes desc; fields name,first_release_date,cover.image_id,hypes; limit 10;")
        async let big: JSONValue? = {
            guard let u = URL(string: "https://dontdateleos.github.io/Rooms/releases.json"),
                  let (d, _) = try? await URLSession.shared.data(from: u) else { return nil }
            return try? JSONDecoder().decode(JSONValue.self, from: d)
        }()
        let queues = [(await films).map { OutSoon.screen($0, kind: .film) } ?? [],
                      (await shows).map { OutSoon.screen($0, kind: .tv) } ?? [],
                      (await games).map(OutSoon.games) ?? []]
        return OutSoon.pick(big: (await big).map(OutSoon.big) ?? [], queues: queues, today: now, until: until, kinds: kinds)
    }

    public func detail(_ hit: Work) async -> Work {
        let raw = String(hit.id.split(separator: ":").dropFirst().first ?? "")
        guard !PartID.isPart(hit.id), !raw.isEmpty else { return hit }
        switch hit.kind {
        case .film: return (try? await worker.tmdb("movie/\(raw)", ["append_to_response": "credits"])).map { Sources.filmDetail($0, over: hit) } ?? hit
        case .tv: return (try? await worker.tmdb("tv/\(raw)", ["append_to_response": "credits"])).map { Sources.showDetail($0, over: hit) } ?? hit
        case .book: return (try? await worker.openLibrary("/works/\(raw).json")).map { Sources.bookDetail($0, over: hit) } ?? hit
        case .game:
            let q = "where id = \(Int(raw) ?? 0); fields name,summary,first_release_date,genres.name,themes.name,involved_companies.company.name,involved_companies.developer;"
            return (try? await worker.igdb("games", body: q)).map { Sources.gameDetail($0, over: hit) } ?? hit
        }
    }

    /// a title's wide still, for one logged before we kept it (findBackdrop in index.html):
    /// TMDB's backdrop, or a game's own artwork, else its first screenshot. "" means it has none.
    public func backdrop(_ w: Work) async -> String? {
        let raw = String(w.id.split(separator: ":").dropFirst().first ?? "")
        guard !PartID.isPart(w.id), Int(raw) != nil else { return nil }
        switch w.kind {
        case .film, .tv:
            guard let d = try? await worker.tmdb((w.kind == .film ? "movie/" : "tv/") + raw) else { return nil }
            return d["backdrop_path"]?.string ?? ""
        case .game:
            guard let g = try? await worker.igdb("games", body: "fields artworks.image_id,screenshots.image_id; where id = \(raw);") else { return nil }
            return Sources.gameStill(g)
        case .book: return nil
        }
    }

    public func airing(_ w: Work) async -> Airing? {
        guard w.kind == .tv, !w.isPart, let raw = w.id.split(separator: ":").dropFirst().first,
              let d = try? await worker.tmdb("tv/\(raw)") else { return nil }
        return Airing.parse(d, last: "last_episode_to_air", next: "next_episode_to_air", s: "season_number", e: "episode_number", air: "air_date")
    }

    public func seasons(showId: String) async -> [Work] {
        let raw = showId.split(separator: ":")[1]
        return (try? await worker.tmdb("tv/\(raw)")).map { Sources.seasons($0, showId: showId) } ?? []
    }

    public func episodes(seasonId: String) async -> [Work] {
        guard let p = PartID(seasonId) else { return [] }
        let raw = p.show.split(separator: ":")[1]
        return (try? await worker.tmdb("tv/\(raw)/season/\(p.season)")).map { Sources.episodes($0, seasonId: seasonId) } ?? []
    }

    public func watch(_ w: Work, region: String) async -> WatchOptions? {
        guard w.kind == .film || w.kind == .tv, !PartID.isPart(w.id) else { return nil }
        let path = (w.kind == .film ? "movie/" : "tv/") + w.id.split(separator: ":")[1] + "/watch/providers"
        return (try? await worker.tmdb(path)).map { Sources.watch($0, region: region) }
    }

    public func similar(_ w: Work) async -> [Work] {
        let raw = String(w.id.split(separator: ":")[1])
        switch w.kind {
        case .film, .tv:
            return (try? await worker.tmdb("\(w.kind == .film ? "movie" : "tv")/\(raw)/recommendations")).map { Sources.recommendations($0, kind: w.kind) } ?? []
        case .book:
            guard let d = try? await worker.openLibrary("/works/\(raw).json") else { return [] }
            let subs = (d["subjects"]?.strings ?? []).filter { !$0.isEmpty && !Sources.isBookNoise($0) && $0.count < 40 }.prefix(3)
            let author = (w.creator ?? "").components(separatedBy: ", ").first?.lowercased() ?? ""
            var out: [Work] = []
            for s in subs {
                guard let r = try? await worker.openLibrary("/search.json", ["q": "subject:\"\(s.replacingOccurrences(of: "\"", with: ""))\"", "sort": "rating", "limit": "10",
                                                                          "fields": "key,title,author_name,first_publish_year,cover_i"]) else { continue }
                for b in Sources.books(r, term: "") where (b.creator ?? "").lowercased() != author && !out.contains(where: { $0.id == b.id }) && b.id != w.id { out.append(b) }
            }
            return Array(out.prefix(12))
        case .game:
            let q = "where id = \(Int(raw) ?? 0); fields similar_games.name,similar_games.first_release_date,similar_games.cover.image_id;"
            let g = try? await worker.igdb("games", body: q)
            return (g?.array?.first?["similar_games"]?.array ?? []).prefix(12).compactMap(Sources.game)
        }
    }

    public func findSeries(_ w: Work) async throws -> Series? {
        let raw = String(w.id.split(separator: ":").dropFirst().first ?? "")
        switch w.kind {
        case .film:
            let d = try await worker.tmdb("movie/\(raw)")
            guard let col = d["belongs_to_collection"]?["id"]?.int else { return nil }
            let c = try await worker.tmdb("collection/\(col)")
            let parts = (c["parts"]?.array ?? []).filter { !($0["release_date"]?.string ?? "").isEmpty }
                .sorted { ($0["release_date"]?.string ?? "") < ($1["release_date"]?.string ?? "") }
            guard parts.count >= 2 else { return nil }
            let name = (c["name"]?.string ?? "").replacingOccurrences(of: #"\s+Collection$"#, with: "", options: [.regularExpression, .caseInsensitive])
            return Series(name: name, parts: parts.map { p in
                Series.Part(id: p["id"]?.int.map { "film:\($0)" }, title: p["title"]?.string ?? "", year: (p["release_date"]?.string).map { String($0.prefix(4)) },
                            cover: Sources.tmdbImage(p["poster_path"]))
            })
        case .book:
            return Sources.bookSeries(try await worker.series(openLibrary: raw), work: w)
        case .game:
            let set = ["name", "games.name", "games.first_release_date", "games.cover.image_id", "games.version_parent"]
            let q = "where id = \(Int(raw) ?? 0); fields \((set.map { "collections." + $0 } + set.map { "franchises." + $0 }).joined(separator: ","));"
            return Sources.gameSeries(try await worker.igdb("games", body: q))
        case .tv:
            return nil
        }
    }
}
