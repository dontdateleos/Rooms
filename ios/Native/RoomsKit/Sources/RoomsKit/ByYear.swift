import Foundation

/// Best by year: what you've logged, by the year it came out rather than the day you logged it.
/// Best is your stars, then your own order in Ranked, then the newest log. What you put down
/// comes after everything you finished.
public enum ByYear {
    public struct Year: Identifiable, Sendable, Equatable {
        public var year: Int
        /// best first; empty is a gap to fill
        public var ids: [String]
        public var id: Int { year }
    }

    /// films and shows can offer the best of a year you haven't logged
    public static func canFind(_ k: Kind) -> Bool { k == .film || k == .tv }
    /// how far back an empty year is worth showing
    public static let gapYears = 10

    /// Newest first, from the newest year you've logged something from. An empty year shows only
    /// when it's in the last ten and there's something to offer for it.
    public static func shelf(_ s: Snapshot, kind: Kind, today: String = Stamp.today()) -> [Year] {
        let by = grouped(s, kind: kind)
        guard let newest = by.keys.max() else { return [] }
        var years = Set(by.keys)
        if canFind(kind), let now = Int(today.prefix(4)), newest > now - gapYears {
            years.formUnion((now - gapYears + 1)...newest)
        }
        return years.sorted(by: >).map { Year(year: $0, ids: by[$0] ?? []) }
    }

    /// one year's, best first. `shared` leaves out what you logged as Just me, for a picture
    public static func best(_ s: Snapshot, kind: Kind, year: Int, shared: Bool = false) -> [String] {
        let ids = grouped(s, kind: kind)[year] ?? []
        return shared ? ids.filter { !Rank.onlyMine(s, $0) && !partsOnlyMine(s, $0) } : ids
    }

    /// what's well rated from a year and not in your log
    public static func missing(_ found: [Work], _ s: Snapshot, year: Int, today: String = Stamp.today(), max: Int = 10) -> [Work] {
        let had = Set(Rank.scores(s).keys)
        var seen = Set<String>()
        return Array(found.filter { w in
            w.year == String(year) && !((w.release ?? "") > today) && !had.contains(w.id) && seen.insert(w.id).inserted
        }.prefix(max))
    }

    /// a show you only rated parts of, every part of it kept to yourself
    private static func partsOnlyMine(_ s: Snapshot, _ id: String) -> Bool {
        guard !s.mine.contains(where: { $0.workId == id }) else { return false }
        return s.myParts.contains { $0.private == true && Rank.showOf($0.workId) == id }
    }

    private static func grouped(_ s: Snapshot, kind: Kind) -> [Int: [String]] {
        let scores = Rank.scores(s)
        let placed = Library.savedOrder(s, kind: kind)?.items ?? []
        let rank = Dictionary(placed.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        struct Row { var id: String; var year: Int; var done: Int; var score: Double; var rank: Int; var on: String }
        let rows = scores.compactMap { id, score -> Row? in
            guard !PartID.isPart(id) else { return nil }
            let e = s.mine.first { $0.workId == id }
            guard let w = s.work(id) ?? e?.work, w.kind == kind, let y = w.year.flatMap({ Int($0.prefix(4)) }), y > 0 else { return nil }
            return Row(id: id, year: y, done: e.flatMap(Library.dnfWord) == nil ? 1 : 0, score: score, rank: rank[id] ?? .max, on: e?.ratedOn ?? "")
        }
        return Dictionary(grouping: rows, by: \.year).mapValues { rs in
            rs.sorted { a, b in
                if a.done != b.done { return a.done > b.done }
                if a.score != b.score { return a.score > b.score }
                if a.rank != b.rank { return a.rank < b.rank }
                if a.on != b.on { return a.on > b.on }
                return a.id < b.id
            }.map(\.id)
        }
    }
}
