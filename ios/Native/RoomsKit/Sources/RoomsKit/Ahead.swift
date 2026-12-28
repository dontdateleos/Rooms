import Foundation

/// Nobody spoils it for you: what your people say about a part you haven't reached waits until
/// you get there. Only for something you've started and haven't logged. Something you haven't
/// begun still shows what they made of it, which is how you decide to.
public enum Ahead {
    public struct Held: Equatable, Sendable {
        /// "Season 2", "S2 E4", "the whole show", "the whole book"
        public var about: String
        /// where you are: "You're at S1 E6."
        public var you: String
        public var line: String { "\(you) It'll be here when you get there." }
    }

    /// how far into a show you are; a finished season is its number and no episode
    struct Reach: Comparable, Sendable {
        var season: Int
        var episode: Int?
        static func < (a: Reach, b: Reach) -> Bool {
            (a.season, a.episode ?? .max) < (b.season, b.episode ?? .max)
        }
    }

    /// the furthest you've said, ticked off or scored
    static func reach(_ show: String, _ s: Snapshot) -> Reach? {
        var all: [Reach] = []
        if let p = Progress.of(s.myNow(show)?.at, work: nil), let se = p.season, let ep = p.episode { all.append(Reach(season: se, episode: ep)) }
        let parts = s.seen.filter { $0.hasPrefix(show + ":s") } + s.myParts.map(\.workId).filter { $0.hasPrefix(show + ":s") }
        all += parts.compactMap { PartID($0).map { Reach(season: $0.season, episode: $0.episode) } }
        return all.max()
    }

    /// why this one waits, or nil when it's fine to show
    public static func held(_ e: Entry, _ s: Snapshot) -> Held? {
        guard e.userId != s.me.id else { return nil }
        let part = PartID(e.workId)
        let whole = part?.show ?? e.workId
        // you've finished it, or scored this very bit of it
        guard !s.logged(whole), !s.logged(e.workId) else { return nil }
        let now = s.myNow(whole)
        let stopped = e.didNotFinish != nil && e.didNotFinish != "Finished it" ? e.stoppedAt : nil

        if Kind(id: whole) == .tv {
            let mine = reach(whole, s)
            guard now != nil || mine != nil else { return nil }
            let you = mine.map { r in r.episode.map { "You're at S\(r.season) E\($0)." } ?? "You've finished season \(r.season)." } ?? "You've only just started."
            guard let part else {
                // they gave up somewhere you've already been
                if let mine, let p = Progress.of(stopped, work: nil), let se = p.season, let ep = p.episode, Reach(season: se, episode: ep) <= mine { return nil }
                return Held(about: "the whole show", you: you)
            }
            if let mine {
                if let ep = part.episode {
                    if Reach(season: part.season, episode: ep) <= mine { return nil }
                } else {
                    if mine.season > part.season || (mine.season == part.season && mine.episode == nil) { return nil }
                    // on its last episode counts as finished
                    let length = s.work(e.workId)?.length ?? e.work?.length ?? 0
                    if mine.season == part.season, length > 0, (mine.episode ?? 0) >= length { return nil }
                }
            }
            return Held(about: part.episode.map { "S\(part.season) E\($0)" } ?? part.name, you: you)
        }

        guard let now else { return nil }
        let kind = Kind(id: whole)
        let work = now.work ?? s.work(whole)
        let mine = Progress.of(now.at, work: work)
        if (mine?.percent ?? 0) >= 100 { return nil }
        if let a = Progress.of(stopped, work: work)?.percent, let b = mine?.percent, a <= b { return nil }
        let you: String
        if let p = mine?.page { you = "You're on page \(p)." }
        else if let p = mine?.percent { you = "You're \(p)% through." }
        else { you = "You're partway through." }
        return Held(about: "the whole " + kind.label.lowercased(), you: you)
    }

    /// is anyone in that room partway through this? Then what you wrote about it stays out of the
    /// notification: one message goes to all of them, and it can't know how far each has got
    public static func someoneIsOn(_ workId: String, in roomId: String, _ s: Snapshot) -> Bool {
        let mates = Set(s.roomMembers.filter { $0.roomId == roomId }.map(\.userId)).subtracting([s.me.id])
        return s.nows.contains { mates.contains($0.userId) && $0.workId == workId }
    }
}
