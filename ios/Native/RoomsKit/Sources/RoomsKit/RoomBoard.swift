import Foundation

/// What a room's page shows: what each of the others is on, what they loved that you haven't
/// got to, and their latest logs.
public enum RoomBoard {
    static func members(_ s: Snapshot, _ roomId: String) -> Set<String> {
        Set(s.roomMembers.filter { $0.roomId == roomId }.map(\.userId))
    }

    /// the others' whole things on the go, newest first, one each
    public static func onNow(_ s: Snapshot, roomId: String) -> [Now] {
        let them = members(s, roomId).subtracting([s.me.id])
        var seen = Set<String>()
        return s.nows.filter { them.contains($0.userId) && !PartID.isPart($0.workId) && ($0.work ?? s.work($0.workId)) != nil }
            .sorted { ($0.updatedAt ?? $0.startedOn ?? "") > ($1.updatedAt ?? $1.startedOn ?? "") }
            .filter { seen.insert($0.userId).inserted }
    }

    public struct Waiting: Sendable, Equatable {
        public var workId: String
        /// who in the room gave it 4★ or more
        public var lovers: [String]
        public var average: Double
    }

    /// things two or more of the others gave 4★ or more, or one gave 5★, that you haven't
    /// logged: most of you first, then best
    public static func waiting(_ s: Snapshot, roomId: String, limit: Int = 6) -> [Waiting] {
        let them = members(s, roomId).subtracting([s.me.id])
        let pool = (s.taste.isEmpty ? s.feed : s.taste)
            .filter { them.contains($0.userId) && !PartID.isPart($0.workId) && $0.private != true }
        var latest: [String: Entry] = [:]
        for e in pool {
            let k = e.userId + "|" + e.workId
            if let had = latest[k], had.ratedOn >= e.ratedOn { continue }
            latest[k] = e
        }
        var by: [String: [Entry]] = [:]
        for e in latest.values { by[e.workId, default: []].append(e) }
        return by.compactMap { id, es -> Waiting? in
            guard !s.logged(id), s.work(id) != nil else { return nil }
            let lovers = es.filter { $0.score >= 8 }.map(\.userId).sorted()
            guard lovers.count >= 2 || es.contains(where: { $0.score == 10 }) else { return nil }
            let avg = Double(es.map(\.score).reduce(0, +)) / Double(es.count)
            return Waiting(workId: id, lovers: lovers.isEmpty ? es.map(\.userId).sorted() : lovers, average: avg)
        }
        .sorted { ($0.lovers.count, $0.average, $1.workId) > ($1.lovers.count, $1.average, $0.workId) }
        .prefix(limit).map { $0 }
    }

    /// the room's latest logs, yours too, newest first
    public static func lately(_ s: Snapshot, roomId: String, limit: Int = 8) -> [Entry] {
        let all = members(s, roomId)
        let mine = s.mine.filter { $0.private != true && !PartID.isPart($0.workId) && !Feed.quiet($0) }
        return (s.feed.filter { all.contains($0.userId) && !PartID.isPart($0.workId) && !Feed.quiet($0) } + (all.contains(s.me.id) ? mine : []))
            .sorted { ($0.createdAt ?? $0.ratedOn) > ($1.createdAt ?? $1.ratedOn) }
            .prefix(limit).map { $0 }
    }
}
