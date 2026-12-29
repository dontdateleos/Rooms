import Foundation

// You and other people's pages: how close your taste is, how they rate, where you meet,
// what's on their shelf. From openProfile, profTaste, deskOf and the settings sheet in
// index.html. The sums are here, away from SwiftUI, so they can be tested.

/// what someone's page shows that isn't in your snapshot
public struct ProfilePage: Sendable {
    public var profile: Profile
    /// their whole-thing entries you're allowed to see, newest first
    public var entries: [Entry]
    public var lists: [ThemeList]
    public var listItems: [ThemeListItem]
    /// their all-time four
    public var four: [String]
    /// how many they have in all: `entries` stops at the newest two hundred
    public var total: Int?
    public var count: Int { max(total ?? 0, entries.count) }
    public init(profile: Profile, entries: [Entry] = [], lists: [ThemeList] = [], listItems: [ThemeListItem] = [], four: [String] = []) {
        self.profile = profile; self.entries = entries; self.lists = lists; self.listItems = listItems; self.four = four
    }
}

/// a reason on the report form (REPORT_BUILT_IN)
public struct ReportReason: Sendable, Hashable, Identifiable {
    public var id: String
    public var label: String
    public static let all = [ReportReason(id: "abuse", label: "Harassment or bullying"), ReportReason(id: "hate", label: "Hate speech"),
                             ReportReason(id: "sexual", label: "Sexual content"), ReportReason(id: "violence", label: "Violence or threats"),
                             ReportReason(id: "spam", label: "Spam"), ReportReason(id: "spoiler", label: "Spoilers, unmarked"),
                             ReportReason(id: "other", label: "Something else")]
}

public enum People {
    /// each work's newest scored entry, whole things only (lastOf)
    public static func latest(_ es: [Entry]) -> [String: Entry] {
        var by: [String: Entry] = [:]
        for e in es where !PartID.isPart(e.workId) && e.score > 0 {
            if let had = by[e.workId], had.ratedOn >= e.ratedOn { continue }
            by[e.workId] = e
        }
        return by
    }

    /// how many things you both have to have scored before a match means anything
    public static let shareAtLeast = 3

    /// how close your scores run, as For you says it: "72% match"; nil until you share three
    public static func match(mine: [Entry], theirs: [Entry]) -> Int? {
        let a = latest(mine).mapValues(\.tasteScore), b = latest(theirs).mapValues(\.tasteScore)
        guard a.keys.filter({ b[$0] != nil }).count >= shareAtLeast else { return nil }
        let ma = a.isEmpty ? 7 : Double(a.values.reduce(0, +)) / Double(a.count)
        let mb = b.isEmpty ? 7 : Double(b.values.reduce(0, +)) / Double(b.count)
        let r = Taste.corr(a, meanA: ma, b, meanB: mb)
        return max(0, min(99, Int((50 + 50 * r).rounded())))
    }

    /// what they mostly log, as a job on the paper (deskOf)
    public static func desk(_ es: [Entry]) -> String {
        let t = tally(es), n = t.reduce(0) { $0 + $1.count }
        if n < 3 { return "Cub reporter" }
        if t.count >= 3, Double(t[0].count) / Double(n) < 0.4 { return "Editor at large" }
        switch t[0].kind { case .film: return "Film critic"; case .tv: return "TV correspondent"; case .book: return "Books editor"; case .game: return "Games desk" }
    }

    public struct KindCount: Sendable, Hashable { public var kind: Kind; public var count: Int }
    /// how many of each kind, most first
    public static func tally(_ es: [Entry]) -> [KindCount] {
        var seen = Set<String>(), n: [Kind: Int] = [:]
        for e in es where !PartID.isPart(e.workId) && seen.insert(e.workId).inserted {
            n[e.work?.kind ?? Kind(id: e.workId), default: 0] += 1
        }
        return Kind.allCases.compactMap { k in n[k].map { KindCount(kind: k, count: $0) } }.sorted { $0.count > $1.count }
    }

    /// a bar for each half star, and the one they give most
    public struct Rates: Sendable, Equatable {
        public var bins: [Int]
        /// 1...10
        public var mode: Int
        public var count: Int
        public var most: Int { bins.max() ?? 0 }
    }
    /// how they rate, once there are three to go on
    public static func rates(_ es: [Entry]) -> Rates? {
        let l = Array(latest(es).values)
        guard l.count >= 3 else { return nil }
        var bins = Array(repeating: 0, count: 10)
        for e in l { bins[min(10, max(1, e.score)) - 1] += 1 }
        let most = bins.max() ?? 0
        return Rates(bins: bins, mode: (bins.firstIndex(of: most) ?? 0) + 1, count: l.count)
    }

    /// one line of where you meet
    public struct Meet: Sendable, Equatable, Identifiable {
        public var label: String
        public var workId: String
        public var mine: Int?
        public var theirs: Int
        public var id: String { label }
    }
    /// the one you both loved most, the one you're furthest apart on, and the best thing
    /// they've logged that you haven't (profTaste)
    public static func meet(mine: [Entry], theirs: [Entry]) -> [Meet] {
        let m = latest(mine), t = latest(theirs)
        let both = t.values.compactMap { e in m[e.workId].map { (id: e.workId, a: $0.score, b: e.score) } }
        let agree = both.filter { $0.a >= 7 && $0.b >= 7 }
            .sorted { (abs($0.a - $0.b), -($0.a + $0.b), $0.id) < (abs($1.a - $1.b), -($1.a + $1.b), $1.id) }.first
        let fight = both.filter { abs($0.a - $0.b) >= 4 }.sorted { (-abs($0.a - $0.b), $0.id) < (-abs($1.a - $1.b), $1.id) }.first
        let loved = t.values.filter { $0.score >= 8 && m[$0.workId] == nil }
            .sorted { ($0.score, $0.ratedOn, $1.workId) > ($1.score, $1.ratedOn, $0.workId) }.first
        var out: [Meet] = []
        if let a = agree { out.append(Meet(label: "Agree most", workId: a.id, mine: a.a, theirs: a.b)) }
        if let f = fight { out.append(Meet(label: "Disagree most", workId: f.id, mine: f.a, theirs: f.b)) }
        if let l = loved { out.append(Meet(label: "They loved, you haven't", workId: l.workId, mine: nil, theirs: l.score)) }
        return out
    }

    /// your number one of each kind, in your rank order (Favourites on You)
    public static func favourites(_ s: Snapshot) -> [String] {
        Kind.allCases.compactMap { k in
            let r = Library.ranked(s, kind: k)
            return r.placed.first ?? r.unplaced.first
        }
    }

    /// what's wrong with a bio, if anything
    public static func bioProblem(_ b: String) -> String? {
        if b.count > 80 { return "Keep it under 80." }
        if NameFilter.willNotName(b) { return NameFilter.refusal }
        return nil
    }

    /// is this you following them
    public static func following(_ s: Snapshot, _ id: String) -> Bool {
        s.follows.contains { $0.follower == s.me.id && $0.followee == id }
    }
}
