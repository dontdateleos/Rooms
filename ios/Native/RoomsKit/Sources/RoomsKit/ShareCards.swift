import Foundation

/// What the share pictures say: your last seven days, and a room's best of the year.
public enum ShareCards {
    /// what you finished in the last seven days, best first, up to four, with the count and mix
    public struct Week: Sendable {
        public var entries: [Entry]
        public var count: Int
        /// "2 films, a show, a book"
        public var mix: String
    }

    public static func week(_ s: Snapshot, today: String) -> Week? {
        // a picture is for other people: nothing kept to yourself, nor what you'd seen before
        let recent = s.mine.filter { e in
            if e.private == true || e.seenBefore { return false }
            guard let d = FreshTag.days(from: e.ratedOn, to: today) else { return false }
            return (0..<7).contains(d)
        }
        // one per work, your latest
        var seen = Set<String>(), out: [Entry] = []
        for e in recent where seen.insert(e.workId).inserted { out.append(e) }
        guard !out.isEmpty else { return nil }
        let kinds = out.compactMap { e in (e.work ?? s.work(e.workId))?.kind }
        return Week(entries: Array(out.sorted { ($0.score, $0.ratedOn) > ($1.score, $1.ratedOn) }.prefix(4)), count: out.count, mix: mix(kinds))
    }

    /// "2 films, a show, a book": most first, a/an for one
    public static func mix(_ kinds: [Kind]) -> String {
        let counts = Kind.allCases.compactMap { k -> (Kind, Int)? in
            let n = kinds.filter { $0 == k }.count
            return n > 0 ? (k, n) : nil
        }.sorted { $0.1 > $1.1 }
        let words = counts.map { k, n -> String in
            let one: String = switch k { case .film: "a film"; case .tv: "a show"; case .book: "a book"; case .game: "a game" }
            return n == 1 ? one : "\(n) \(k.plural.lowercased())"
        }
        switch words.count {
        case 0: return ""
        case 1, 2: return words.joined(separator: words.count == 2 ? " and " : "")
        default: return words.joined(separator: ", ")
        }
    }

    /// one of a room's top five: what, its average, how many, and who loved it (4★ and up)
    public struct Pick: Sendable {
        public var workId: String
        public var average: Double
        public var count: Int
        public var lovers: [String]
    }

    /// a room's best of the year: whole things two or more of you logged, highest average
    /// first (more of you breaks a tie), then what one of you loved. Nothing under 3½★: this is the best of it
    public static func roomYear(_ s: Snapshot, roomId: String, year: String) -> [Pick] {
        let members = Set(s.roomMembers.filter { $0.roomId == roomId }.map(\.userId))
        let pool = (s.taste.isEmpty ? s.mine + s.feed : s.taste)
            .filter { members.contains($0.userId) && $0.ratedOn.hasPrefix(year) && !PartID.isPart($0.workId) && $0.private != true && !$0.seenBefore }
        // each person's latest on each work
        let byWork = Dictionary(grouping: Review.latest(pool), by: \.workId)
        let picks = byWork.map { id, es in
            Pick(workId: id, average: Double(es.map(\.score).reduce(0, +)) / Double(es.count), count: es.count,
                 lovers: es.filter { $0.score >= 8 }.sorted { ($0.score, $1.userId) > ($1.score, $0.userId) }.map(\.userId))
        }
        .filter { $0.average >= 7 }
        let order: (Pick, Pick) -> Bool = { a, b in (a.average, a.count, b.workId) > (b.average, b.count, a.workId) }
        let shared = picks.filter { $0.count >= 2 }.sorted(by: order)
        let singles = picks.filter { $0.count < 2 }.sorted(by: order)
        return Array((shared + singles).prefix(5))
    }
}
