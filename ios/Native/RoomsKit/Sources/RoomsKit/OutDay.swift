import Foundation

/// "The Bride! is out today": what on your Up next to be told about, on the day. The phone keeps
/// these itself; nothing is sent anywhere.
public enum OutDay {
    public struct Item: Equatable, Sendable {
        public var workId: String
        public var title: String
        /// yyyy-MM-dd
        public var day: String
        public init(workId: String, title: String, day: String) { self.workId = workId; self.title = title; self.day = day }
    }

    /// a phone holds 64 waiting notifications for an app; this leaves room
    public static let most = 40

    /// what's on Up next and still to come, soonest first. `dates` are newer ones than we'd saved,
    /// as a release gets moved
    public static func coming(_ s: Snapshot, today: String, dates: [String: String] = [:]) -> [Item] {
        var had = Set<String>()
        return s.upNext.compactMap { i -> Item? in
            guard let w = i.work ?? s.work(i.workId), !PartID.isPart(w.id), !s.logged(w.id), had.insert(w.id).inserted else { return nil }
            guard let day = dates[w.id] ?? w.release, day.count == 10, day > today else { return nil }
            return Item(workId: w.id, title: w.title, day: day)
        }
        .sorted { ($0.day, $0.title) < ($1.day, $1.title) }
        .prefix(most).map { $0 }
    }
}
