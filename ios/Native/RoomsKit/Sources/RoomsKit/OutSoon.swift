import Foundation

/// Coming out: the most anticipated things in the next four months, not just the next few by
/// date (renderWaiting in index.html). The big ones picked by hand come first (releases.json
/// on the website, the only way to rank books and new seasons), then each medium's own
/// measure of hype, a few from each in turn, shown in the order they land.
public enum OutSoon {
    public static let days = 120
    public static let most = 8

    public struct Item: Hashable, Sendable, Identifiable {
        public var work: Work
        /// yyyy-MM-dd
        public var date: String
        /// "In cinemas", "Netflix"
        public var place: String?
        public var hype: Double
        public var id: String { work.id }
        public init(work: Work, date: String, place: String? = nil, hype: Double = 0) {
            var w = work; w.release = date
            self.work = w; self.date = date; self.place = place; self.hype = hype
        }
    }

    /// discover/movie or discover/tv
    public static func screen(_ d: JSONValue, kind: Kind) -> [Item] {
        (d["results"]?.array ?? []).compactMap { r in
            guard let id = r["id"]?.int, let t = r["title"]?.string ?? r["name"]?.string,
                  let day = r["release_date"]?.string ?? r["first_air_date"]?.string, day.count >= 10 else { return nil }
            let w = Work(id: "\(kind.rawValue):\(id)", kind: kind, title: t, year: String(day.prefix(4)), cover: Sources.tmdbImage(r["poster_path"]))
            return Item(work: w, date: String(day.prefix(10)), hype: r["popularity"]?.double ?? 0)
        }
    }

    /// IGDB games with first_release_date and hypes
    public static func games(_ d: JSONValue) -> [Item] {
        (d.array ?? []).compactMap { x in
            guard let w = Sources.game(x), let s = x["first_release_date"]?.int else { return nil }
            let day = String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(s))).prefix(10))
            return Item(work: w, date: day, hype: Double(x["hypes"]?.int ?? 0))
        }
    }

    /// releases.json: { items: [{ id, kind, title, year, creator, cover, date, where }] }
    public static func big(_ d: JSONValue) -> [Item] {
        (d["items"]?.array ?? []).compactMap { x in
            guard let id = x["id"]?.string, let k = x["kind"]?.string.flatMap(Kind.init(rawValue:)),
                  let t = x["title"]?.string, let day = x["date"]?.string else { return nil }
            let w = Work(id: id, kind: k, title: t, year: x["year"]?.string, cover: x["cover"]?.string, creator: x["creator"]?.string)
            return Item(work: w, date: day, place: x["where"]?.string)
        }
    }

    /// the hand-picked first (leaving room for two more), then the most hyped of each medium in
    /// turn; anything under a sixth or so of its medium's top hype stays off, as a shorter list
    /// beats filler. Soonest first.
    public static func pick(big: [Item], queues: [[Item]], today: String, until: String, kinds: Set<Kind> = Set(Kind.allCases)) -> [Item] {
        func soon(_ x: Item) -> Bool { x.date >= today && x.date <= until && kinds.contains(x.work.kind) }
        var seen = Set<String>(), out: [Item] = []
        func take(_ x: Item) { if out.count < most, seen.insert(x.id).inserted { out.append(x) } }
        big.filter(soon).prefix(most - 2).forEach(take)
        var qs = queues.map { q -> [Item] in
            let s = q.filter(soon).sorted { $0.hype > $1.hype }
            let top = s.first?.hype ?? 0
            return s.filter { $0.hype >= top * 0.15 }
        }
        while out.count < most && qs.contains(where: { !$0.isEmpty }) {
            for i in qs.indices {
                while !qs[i].isEmpty {
                    let x = qs[i].removeFirst()
                    if !seen.contains(x.id) { take(x); break }
                }
            }
        }
        return out.sorted { $0.date < $1.date }
    }
}
