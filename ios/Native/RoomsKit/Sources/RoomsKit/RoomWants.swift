import Foundation

/// "Wanted in here": what two or more of a room have on their Up next. Up next is private, so it
/// only counts people who've said this room can see theirs, and only they get the answer. A title
/// on one person's list alone is never in it.
public struct RoomWants: Codable, Equatable, Sendable {
    public struct Want: Codable, Equatable, Sendable, Identifiable {
        public var workId: String
        public var who: [String]
        public var work: Work?
        public var id: String { workId }
        public init(workId: String, who: [String], work: Work? = nil) { self.workId = workId; self.who = who; self.work = work }
        enum CodingKeys: String, CodingKey { case workId = "work_id", who, work }
    }
    /// you share yours with this room
    public var on: Bool
    /// everyone who does
    public var sharers: [String]
    public var wants: [Want]
    public init(on: Bool = false, sharers: [String] = [], wants: [Want] = []) { self.on = on; self.sharers = sharers; self.wants = wants }

    /// "mo, ali and you"
    public func names(_ w: Want, _ s: Snapshot) -> String {
        let others = w.who.filter { $0 != s.me.id }.map { s.person($0)?.handle ?? "someone" }
        return Feed.list(others + (w.who.contains(s.me.id) ? ["you"] : []), max: 4)
    }

    /// what a reel of these can stop on tonight: out, and not something you've logged or are on
    public func reel(_ s: Snapshot, time: Spin.Time = .any, today: String, known: [String: Work] = [:]) -> [Work] {
        wants.compactMap { known[$0.workId] ?? $0.work ?? s.work($0.workId) }
            .filter { !s.logged($0.id) && s.myNow($0.id) == nil && !(($0.release ?? "") > today) && Spin.fits($0, time) }
    }
}
