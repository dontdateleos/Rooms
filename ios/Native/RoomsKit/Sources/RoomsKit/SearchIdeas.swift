import Foundation

/// What search shows before you type: what you looked for lately, and what your people
/// logged this week.
public enum SearchIdeas {
    public static let keep = 6

    /// newest first, no repeats (case aside), at most `keep`
    public static func remember(_ term: String, in recent: [String]) -> [String] {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return recent }
        return Array(([t] + recent.filter { $0.lowercased() != t.lowercased() }).prefix(keep))
    }

    /// someone who hasn't logged three things yet, who gets "Seen any of these?". A show logged
    /// an episode at a time is one thing
    public static func isNew(_ s: Snapshot) -> Bool {
        Set((s.mine + s.myParts).map { PartID.showOf($0.workId) }).count < 3
    }

    /// the covers under "Seen any of these?": one of each kind in turn, of the kinds chosen
    public static func famous(_ all: [Work], kinds: [Kind], limit: Int = 12) -> [Work] {
        Popular.deal(kinds.map { k in all.filter { $0.kind == k } }, max: limit)
    }

    public struct Pick: Equatable, Sendable {
        public var workId: String
        /// who logged it, newest first
        public var who: [String]
    }

    /// the titles other people logged in the last `days` days, most-logged then newest first;
    /// leaves out parts (episodes, seasons) and private logs
    public static func thisWeek(_ feed: [Entry], me: String, today: String, days: Int = 7, limit: Int = 10) -> [Pick] {
        var order: [String] = []
        var who: [String: [String]] = [:]
        let es = feed.filter { e in
            guard e.userId != me, e.private != true, e.part != true, !PartID.isPart(e.workId),
                  let g = FreshTag.days(from: e.ratedOn, to: today) else { return false }
            return (0..<days).contains(g)
        }
        .sorted { ($0.createdAt ?? $0.ratedOn) > ($1.createdAt ?? $1.ratedOn) }
        for e in es {
            if who[e.workId] == nil { order.append(e.workId) }
            if who[e.workId]?.contains(e.userId) != true { who[e.workId, default: []].append(e.userId) }
        }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return order.sorted { (who[$0]!.count, -rank[$0]!) > (who[$1]!.count, -rank[$1]!) }
            .prefix(limit).map { Pick(workId: $0, who: who[$0]!) }
    }
}
