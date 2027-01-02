import Foundation

/// Home's Tonight: one thing from your Up next to start now, picked by how much your people
/// loved it and whether it's on one of your services, with the reason said.
public enum Tonight {
    public struct Pick: Hashable, Sendable, Identifiable {
        public var work: Work
        public var reason: String
        /// the friend whose score is the reason, if one is
        public var who: String?
        public var weight: Int
        /// what they gave it and what they said, a spoiler left out
        public var score: Int?
        public var note: String?
        public var id: String { work.id }
    }

    /// where each of your people stands now on every title: a second log replaces the first
    static func latest(_ s: Snapshot) -> [String: [Entry]] {
        var latest: [String: Entry] = [:]
        for e in s.tasteEntries where e.userId != s.me.id {
            let k = e.userId + "|" + e.workId
            if let had = latest[k], (had.ratedOn, had.createdAt ?? "") >= (e.ratedOn, e.createdAt ?? "") { continue }
            latest[k] = e
        }
        return Dictionary(grouping: latest.values, by: \.workId)
    }

    /// whoever liked it most
    static func best(_ es: [Entry]) -> Entry? {
        es.max { ($0.tasteScore, $0.ratedOn, $0.id) < ($1.tasteScore, $1.ratedOn, $1.id) }
    }

    /// Up next that's out, not logged and not on the go, best first.
    /// `on` says which of your services a title streams on, by name.
    public static func picks(_ s: Snapshot, today: String, on: (String) -> [String] = { _ in [] }) -> [Pick] {
        let theirs = latest(s)
        var out: [Pick] = []
        for (i, item) in Library.arranged(s).enumerated() {
            guard let w = item.work ?? s.work(item.workId), !PartID.isPart(w.id), !s.logged(w.id),
                  !((w.release ?? "") > today), s.myNow(w.id) == nil else { continue }
            let best = Self.best(theirs[w.id] ?? [])
            let services = on(w.id)
            // three and a half stars or more lifts it; under three counts against it, so a
            // friend's one star never beats something nobody's said anything about
            var weight = best.map { $0.tasteScore >= 7 ? $0.tasteScore * 10 : min(0, $0.tasteScore - 6) * 10 } ?? 0
            if !services.isEmpty { weight += 30 }
            if w.kind == .film || w.kind == .tv { weight += 5 }
            weight -= min(i, 20)   // what you put on Up next first goes a little higher
            var bits: [String] = []
            var who: String?
            if let best, best.tasteScore >= 7 {
                who = best.userId
                bits.append("\(s.person(best.userId)?.handle ?? "A friend") gave it \(Score.label(best.score))")
            }
            if let first = services.first { bits.append("on " + first) }
            let said = bits.joined(separator: " · ")
            let reason = bits.isEmpty ? "From your Up next" : who == nil ? said.capitalisedFirst : said
            let note = who == nil ? "" : Feed.noteText(best?.note)
            out.append(Pick(work: w, reason: reason, who: who, weight: weight, score: who == nil ? nil : best?.score, note: note.isEmpty ? nil : note))
        }
        return out.sorted { $0.weight > $1.weight }
    }

    /// Which of them today opens on, so it isn't the same one every night: the best five take
    /// turns, a day each. Those with a reason to say come first; ones a friend didn't like
    /// (their weight's well under zero) never open it.
    public static func start(_ picks: [Pick], today: String) -> Int {
        let good = picks.prefix(5).filter { $0.weight > -9 }
        let said = good.filter { $0.reason != "From your Up next" }.count
        let turns = said >= 2 ? said : good.count
        guard turns > 1, let d = Stamp.date(today) else { return 0 }
        let day = Int((d.timeIntervalSinceReferenceDate / 86400).rounded())
        return ((day % turns) + turns) % turns
    }
}

/// Home's Your month: how much you finished this month, a bar for each week, your best of
/// the month and the mix of kinds.
public struct MonthSoFar: Sendable {
    public var name: String
    public var lastName: String
    public var count: Int
    /// last month, to say more or fewer
    public var before: Int
    /// days 1–7, 8–14, 15–21, 22–28, 29 on; only as far as today
    public var weeks: [Int]
    public var best: Entry?
    public var mix: [(kind: Kind, n: Int)]

    /// nil when nothing's been finished this month
    public static func of(_ s: Snapshot, today: String) -> MonthSoFar? {
        guard let t = Stamp.date(today) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let ym = String(today.prefix(7))
        let prev = cal.date(byAdding: .month, value: -1, to: t).map { String(Stamp.dayString($0).prefix(7)) } ?? ""
        // finished means finished: not what you gave up on, nor what you'd seen before you joined
        let mine = s.mine.filter { $0.userId == s.me.id && !PartID.isPart($0.workId) && !$0.gaveUp && $0.context?["before"]?.bool != true }
        let now = mine.filter { $0.ratedOn.hasPrefix(ym) }
        guard !now.isEmpty else { return nil }
        let day = Int(today.dropFirst(8).prefix(2)) ?? 1
        var weeks = Array(repeating: 0, count: min(5, (day - 1) / 7 + 1))
        for e in now {
            let d = Int(e.ratedOn.dropFirst(8).prefix(2)) ?? 1
            let w = min(4, (d - 1) / 7)
            if w < weeks.count { weeks[w] += 1 }
        }
        let best = now.max { ($0.score, $0.ratedOn) < ($1.score, $1.ratedOn) }
        var kinds: [Kind: Int] = [:]
        for e in now { if let k = (e.work ?? s.work(e.workId))?.kind { kinds[k, default: 0] += 1 } }
        let mix = Kind.allCases.compactMap { k in kinds[k].map { (kind: k, n: $0) } }.sorted { $0.n > $1.n }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "LLLL"
        let last = cal.date(byAdding: .month, value: -1, to: t).map { f.string(from: $0) } ?? ""
        return MonthSoFar(name: f.string(from: t), lastName: last, count: now.count, before: mine.filter { $0.ratedOn.hasPrefix(prev) }.count,
                     weeks: weeks, best: best, mix: mix)
    }

    /// "3 more than November", "Same as November", "2 fewer than November"
    public var against: String? {
        guard before > 0 else { return nil }
        if count == before { return "Same as " + lastName }
        return count > before ? "\(count - before) more than \(lastName)" : "\(before - count) fewer than \(lastName)"
    }
}

extension String {
    var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
}
