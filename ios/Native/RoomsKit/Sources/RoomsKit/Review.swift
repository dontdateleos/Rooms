import Foundation

/// Your year in review, and each room's month in awards: the sums behind the slides and the
/// Feed's award cards, kept here so they can be tested.
public enum Review {
    /// a fall this big (in half stars) from a show's best season counts as jumping the shark
    public static let sharkDrop = 3

    // MARK: jumping the shark

    public struct Shark: Equatable, Sendable {
        public var show: String
        /// the season it was best at, and the season it fell at
        public var peakSeason: Int
        public var fellSeason: Int
        /// half stars, averaged over `who`
        public var peak: Int
        public var low: Int
        public var who: [String]
    }

    /// each person's score for each season of each show: the season's own log, else the
    /// average of their logs of its episodes
    static func seasons(_ es: [Entry]) -> [String: [String: [Int: (score: Int, on: String)]]] {
        var own: [String: [String: [Int: (Int, String)]]] = [:]
        var eps: [String: [String: [Int: [(Int, String)]]]] = [:]
        for e in es.sorted(by: { $0.ratedOn < $1.ratedOn }) {
            guard let p = PartID(e.workId) else { continue }
            if p.isEpisode { eps[e.userId, default: [:]][p.show, default: [:]][p.season, default: []].append((e.score, e.ratedOn)) }
            else { own[e.userId, default: [:]][p.show, default: [:]][p.season] = (e.score, e.ratedOn) }
        }
        var out: [String: [String: [Int: (score: Int, on: String)]]] = [:]
        for (u, shows) in eps {
            for (show, ss) in shows {
                for (s, list) in ss {
                    let avg = Int((Double(list.map { $0.0 }.reduce(0, +)) / Double(list.count)).rounded())
                    out[u, default: [:]][show, default: [:]][s] = (avg, list.map { $0.1 }.max() ?? "")
                }
            }
        }
        for (u, shows) in own { for (show, ss) in shows { for (s, v) in ss { out[u, default: [:]][show, default: [:]][s] = (v.0, v.1) } } }
        return out
    }

    /// shows that fell off for someone, the fall logged in `period` ("2026" or "2026-11", nil
    /// for any time); one per show, with everyone it fell off for, most people first
    public static func sharks(_ es: [Entry], period: String? = nil) -> [Shark] {
        var falls: [String: [(user: String, peakSeason: Int, fellSeason: Int, peak: Int, low: Int)]] = [:]
        for (u, shows) in seasons(es) {
            for (show, ss) in shows {
                let order = ss.keys.sorted()
                var best = Int.min, bestSeason = 0
                for s in order {
                    let v = ss[s]!
                    if best != Int.min, best - v.score >= sharkDrop {
                        if period.map({ v.on.hasPrefix($0) }) ?? true {
                            falls[show, default: []].append((u, bestSeason, s, best, v.score))
                        }
                        break
                    }
                    if v.score > best { best = v.score; bestSeason = s }
                }
            }
        }
        return falls.map { show, fs in
            // the season most of them fell at
            let fell = Dictionary(grouping: fs, by: { $0.fellSeason }).max { a, b in (a.value.count, -a.key) < (b.value.count, -b.key) }!.value
            func avg(_ xs: [Int]) -> Int { Int((Double(xs.reduce(0, +)) / Double(xs.count)).rounded()) }
            return Shark(show: show, peakSeason: fell.map { $0.peakSeason }.min() ?? 1, fellSeason: fell[0].fellSeason,
                         peak: avg(fell.map { $0.peak }), low: avg(fell.map { $0.low }), who: fell.map { $0.user }.sorted())
        }
        .sorted { ($0.who.count, $0.peak - $0.low, $1.show) > ($1.who.count, $1.peak - $1.low, $0.show) }
    }

    // MARK: the year

    public struct Pick: Equatable, Sendable {
        public var workId: String
        /// each person's score, half stars
        public var scores: [String: Int]
        public var average: Double { Double(scores.values.reduce(0, +)) / Double(max(1, scores.count)) }
    }

    public struct Year: Equatable, Sendable {
        public var year: String
        public var finished: Int
        public var byKind: [Kind: Int]
        /// your five best, best first
        public var top: [Entry]
        public var shark: Shark?
        public var gaveUp: [Entry]
        /// the room's lowest average, of things at least two of you logged
        public var roomWorst: Pick?
        /// nothing whole was logged, so what's counted is shows logged by the season or episode
        public var byParts = false
    }

    /// shows someone logged a season or an episode at a time, one entry each: the average of
    /// their seasons, on the last day of it
    static func fromParts(_ es: [Entry]) -> [Entry] {
        let es = es.filter { PartID.isPart($0.workId) && !$0.gaveUp }
        let scores = seasons(es)
        return Dictionary(grouping: es, by: { PartID($0.workId)?.show ?? "" }).compactMap { show, logs in
            guard !show.isEmpty, var e = logs.max(by: { ($0.ratedOn, $0.id) < ($1.ratedOn, $1.id) }),
                  let ss = scores[e.userId]?[show]?.values, !ss.isEmpty else { return nil }
            e.workId = show; e.work = nil
            e.score = Int((Double(ss.map { $0.score }.reduce(0, +)) / Double(ss.count)).rounded())
            return e
        }
    }

    /// best first, then newest; where the same kind has the same stars, your Ranked order
    /// settles it (`order`: each kind's titles as you placed them)
    static func best(_ es: [Entry], order: [Kind: [String]], kindOf: (String) -> Kind?) -> [Entry] {
        var out = es.sorted { ($0.score, $0.ratedOn, $0.id) > ($1.score, $1.ratedOn, $1.id) }
        for (kind, ids) in order {
            let place = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            for score in Set(out.map(\.score)) {
                // the slots this kind has among these stars, filled again in your order
                let slots = out.indices.filter { out[$0].score == score && place[out[$0].workId] != nil && kindOf(out[$0].workId) == kind }
                let mine = slots.map { out[$0] }.sorted { place[$0.workId]! < place[$1.workId]! }
                for (i, e) in zip(slots, mine) { out[i] = e }
            }
        }
        return out
    }

    /// whole works only, your latest log of each
    static func latest(_ es: [Entry]) -> [Entry] {
        var by: [String: Entry] = [:]
        for e in es where !PartID.isPart(e.workId) && e.part != true {
            let k = e.userId + "|" + e.workId
            guard let had = by[k] else { by[k] = e; continue }
            // two on one day: the one written later
            if (had.ratedOn, had.createdAt ?? "") < (e.ratedOn, e.createdAt ?? "") { by[k] = e }
        }
        return Array(by.values)
    }

    /// `forShare`: the year as other people may see it. A log kept to yourself still counts in
    /// the totals, but its title is never on a picture you send. What a room did leaves those
    /// out either way, and what you'd seen before you joined isn't this year's.
    public static func year(_ y: String, me: String, entries: [Entry], members: Set<String>, forShare: Bool = false,
                            order: [Kind: [String]] = [:], kindOf: (String) -> Kind?) -> Year {
        let inYear = entries.filter { $0.ratedOn.hasPrefix(y) && !$0.seenBefore }
        let all = latest(inYear.filter { $0.userId == me })
        // finished means finished, as Home's month and the Journal count it
        var done = all.filter { !$0.gaveUp }
        var named = forShare ? latest(inYear.filter { $0.userId == me && $0.private != true }) : all
        // somebody who only scores seasons and episodes still had a year
        let parts = done.isEmpty ? fromParts(inYear.filter { $0.userId == me }) : []
        if !parts.isEmpty {
            done = parts
            named += forShare ? fromParts(inYear.filter { $0.userId == me && $0.private != true }) : parts
        }
        var byKind: [Kind: Int] = [:]
        for e in done { if let k = kindOf(e.workId) { byKind[k, default: 0] += 1 } }
        let top = best(named.filter { !$0.gaveUp }, order: order, kindOf: kindOf).prefix(5)
        let gave = named.filter(\.gaveUp).sorted { $0.ratedOn > $1.ratedOn }
        // the best season can be from before the year; only the fall has to be in it
        let shark = sharks(entries.filter { $0.userId == me && !(forShare && $0.private == true) }, period: y).first
        let room = latest(inYear.filter { members.contains($0.userId) && $0.private != true })
        let worst = picks(room).filter { $0.scores.count >= 2 && $0.average <= 5 }
            .min { ($0.average, -$0.scores.count, $0.workId) < ($1.average, -$1.scores.count, $1.workId) }
        return Year(year: y, finished: done.count, byKind: byKind, top: Array(top), shark: shark, gaveUp: gave, roomWorst: worst,
                    byParts: !parts.isEmpty)
    }

    static func picks(_ latest: [Entry]) -> [Pick] {
        Dictionary(grouping: latest, by: \.workId).map { id, es in
            Pick(workId: id, scores: Dictionary(es.map { ($0.userId, $0.tasteScore) }, uniquingKeysWith: { a, _ in a }))
        }
    }

    // MARK: the room's month

    public struct Award: Equatable, Sendable {
        public enum Kind: String, Sendable { case best, argued, shark, gaveUp }
        public var kind: Kind
        public var workId: String
        public var scores: [String: Int]
        /// for the shark: the fall
        public var shark: Shark?
        /// for giving up: who did
        public var quit: [String] = []
    }

    /// Best, Most argued, Jumped the shark and Gave up, for one room's month ("2026-11");
    /// any that nothing earned is left out
    /// what the room can't see (a log kept to yourself) and what isn't news don't count
    public static func awards(month: String, entries: [Entry], members: Set<String>) -> [Award] {
        var had = Set<String>()
        let entries = entries.filter { $0.private != true && !Feed.quiet($0) && had.insert($0.id).inserted }
        let inMonth = entries.filter { $0.ratedOn.hasPrefix(month) && members.contains($0.userId) }
        let ps = picks(latest(inMonth))
        var out: [Award] = []
        let shared = ps.filter { $0.scores.count >= 2 }
        let best = shared.max { ($0.average, $0.scores.count, $1.workId) < ($1.average, $1.scores.count, $0.workId) }
            ?? ps.filter { ($0.scores.values.first ?? 0) >= 8 }.max { ($0.average, $1.workId) < ($1.average, $0.workId) }
        if let best, best.average >= 7 { out.append(Award(kind: .best, workId: best.workId, scores: best.scores)) }
        func spread(_ p: Pick) -> Int { (p.scores.values.max() ?? 0) - (p.scores.values.min() ?? 0) }
        if let a = shared.filter({ spread($0) >= 4 && $0.workId != best?.workId })
            .max(by: { (spread($0), $0.scores.count, $1.workId) < (spread($1), $1.scores.count, $0.workId) }) {
            out.append(Award(kind: .argued, workId: a.workId, scores: a.scores))
        }
        if let s = sharks(entries.filter { members.contains($0.userId) }, period: month).first {
            out.append(Award(kind: .shark, workId: s.show, scores: [:], shark: s))
        }
        let quits = Dictionary(grouping: latest(inMonth).filter(\.gaveUp), by: \.workId)
        if let q = quits.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) {
            out.append(Award(kind: .gaveUp, workId: q.key, scores: [:], quit: q.value.map(\.userId).sorted()))
        }
        return out
    }

    /// the month the Feed shows awards for: last month's, final, through the first week of this
    /// one; after that this month's so far, with how many days are left of it
    public static func awardsShown(today: String) -> (month: String, final: Bool, daysLeft: Int)? {
        let parts = today.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        if parts[2] <= 7 {
            let (y, m) = parts[1] == 1 ? (parts[0] - 1, 12) : (parts[0], parts[1] - 1)
            return (String(format: "%04d-%02d", y, m), true, 0)
        }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let first = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: 1))!
        let days = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        return (String(format: "%04d-%02d", parts[0], parts[1]), false, days - parts[2])
    }

    /// the year a room can share: the one just gone through January, else this one
    public static func roomYear(today: String) -> String { storyYear(today: today) ?? String(today.prefix(4)) }

    /// the year Home's orange card is for: the one on offer, until it's been opened or closed
    public static func yearCard(today: String, done: String) -> String? {
        storyYear(today: today).flatMap { $0 == done ? nil : $0 }
    }

    /// the year in review on offer: December's own year, and last year through January
    public static func storyYear(today: String) -> String? {
        let parts = today.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        if parts[1] == 12 { return String(parts[0]) }
        if parts[1] == 1 { return String(parts[0] - 1) }
        return nil
    }
}
