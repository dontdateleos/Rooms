import Foundation

// Library: Up next (what you mean to get to, and what you're in the middle of), Journal
// (every log, by month) and Ranked (your order per kind). From renderShelf, paintDiary and
// cabinetRows in index.html.

public enum Library {
    /// Up next's one row of filters. Only the ones with something behind them are offered.
    public enum Filter: Hashable, Sendable { case out, kind(Kind), mine, soon }
    public struct FilterCount: Hashable, Sendable {
        public var filter: Filter
        public var n: Int
    }

    /// your list in the order you put it in; the newest first until you've moved one, and
    /// anything added since you last moved one goes on top, where you'd look for it
    public static func arranged(_ s: Snapshot) -> [ListItem] {
        guard s.upNext.contains(where: { $0.position != nil }) else { return s.upNext }
        return s.upNext.sorted { ($0.position ?? -1, $1.addedAt ?? "") < ($1.position ?? -1, $0.addedAt ?? "") }
    }

    /// how many are waiting, for Home's headline: what you're on is counted there already
    public static func waiting(_ s: Snapshot, today: String) -> Int {
        upNext(s, today: today).filter { s.myNow($0.id) == nil }.count
    }

    /// what Up next holds: your list, plus anything you're in the middle of that isn't on
    /// it. Once you've moved one it keeps your order; until then what you're on comes first,
    /// then what's out before what's coming, then by release.
    public static func upNext(_ s: Snapshot, today: String) -> [Work] {
        let arranged = s.upNext.contains { $0.position != nil }
        var rows = self.arranged(s).compactMap { $0.work ?? s.work($0.workId) }
        let have = Set(rows.map(\.id))
        let nows = s.nows.filter { $0.userId == s.me.id && !PartID.isPart($0.workId) && !have.contains($0.workId) }
            .compactMap { $0.work ?? s.work($0.workId) }
        rows += nows
        if !arranged {
            let soon = { (w: Work) in (w.release ?? "") > today }
            rows = rows.enumerated().sorted { a, b in
                let na = s.myNow(a.element.id) != nil, nb = s.myNow(b.element.id) != nil
                if na != nb { return na }
                let sa = soon(a.element), sb = soon(b.element)
                if sa != sb { return !sa }
                if (a.element.release ?? "") != (b.element.release ?? "") { return (a.element.release ?? "") < (b.element.release ?? "") }
                return a.offset < b.offset
            }.map(\.element)
        }
        return rows
    }

    /// what you're on, whole things, the one you touched last first: it leads Up next
    public static func onNow(_ s: Snapshot) -> [Now] {
        s.nows.filter { $0.userId == s.me.id && !PartID.isPart($0.workId) && ($0.work ?? s.work($0.workId)) != nil }
            .sorted { ($0.updatedAt ?? $0.startedOn ?? "") > ($1.updatedAt ?? $1.startedOn ?? "") }
    }

    /// the filters worth showing, with how many each has
    public static func filters(_ rows: [Work], today: String, onMine: (String) -> Bool = { _ in false }) -> [FilterCount] {
        let all: [Filter] = [.out] + Kind.allCases.map { .kind($0) } + [.mine, .soon]
        return all.map { f in FilterCount(filter: f, n: filter(rows, f, today: today, onMine: onMine).count) }.filter { $0.n > 0 }
    }

    /// `onMine` says whether a title streams on one of your services ("On your services")
    public static func filter(_ rows: [Work], _ f: Filter, today: String, onMine: (String) -> Bool = { _ in false }) -> [Work] {
        rows.filter { w in
            let soon = (w.release ?? "") > today
            switch f {
            case .out: return !soon
            case .kind(let k): return w.kind == k
            case .soon: return soon
            case .mine: return onMine(w.id)
            }
        }
    }

    /// what your people gave each title, their latest score, newest first. The Feed only has
    /// the newest posts, so your rooms' whole history is read as well.
    public static func theirScores(_ s: Snapshot) -> [String: [Entry]] {
        var latest: [String: Entry] = [:]
        for e in s.taste + s.feed where e.userId != s.me.id && !PartID.isPart(e.workId) {
            let k = e.userId + "|" + e.workId
            if let had = latest[k], (had.ratedOn, had.createdAt ?? "") >= (e.ratedOn, e.createdAt ?? "") { continue }
            latest[k] = e
        }
        return Dictionary(grouping: latest.values, by: \.workId)
            .mapValues { $0.sorted { ($0.ratedOn, $0.createdAt ?? "", $0.id) > ($1.ratedOn, $1.createdAt ?? "", $1.id) } }
    }

    // MARK: Journal

    /// one line of the diary: a log, or a run of episodes of one season in one month
    public struct Log: Identifiable, Sendable {
        /// the newest of them, when it's a run of episodes
        public var entry: Entry
        /// how many logs it stands for
        public var count = 1
        /// what to draw and open: the whole thing, a show for its seasons and episodes
        public var workId: String
        /// "Season 3", "S1 E2", "4 episodes of S1"; nil for a whole thing
        public var part: String?
        /// half stars; a run of episodes at its average
        public var score: Int
        public var id: String { entry.id }
    }

    public struct Month: Identifiable, Sendable {
        /// "2026-12"
        public var id: String
        public var logs: [Log]
        public var entries: [Entry] { logs.map(\.entry) }
        public init(id: String, logs: [Log]) { self.id = id; self.logs = logs }
    }

    /// every log, newest first, by month, seasons and episodes too; a search reads title and
    /// maker. `year` keeps to one ("2026").
    public static func journal(_ s: Snapshot, kind: Kind?, query: String = "", year: String? = nil) -> [Month] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let es = (s.mine + s.myParts).filter { e in
            guard e.context?["before"]?.bool != true, year == nil || e.ratedOn.hasPrefix(year!) else { return false }
            let show = PartID.showOf(e.workId)
            let w = PartID.isPart(e.workId) ? s.work(show) : e.work ?? s.work(e.workId)
            if let kind, (w?.kind ?? Kind(id: e.workId)) != kind { return false }
            if !q.isEmpty { return [w?.title ?? "", w?.creator ?? ""].joined(separator: " ").lowercased().contains(q) }
            return true
        }
        .sorted { ($0.ratedOn, $0.createdAt ?? "", $0.id) > ($1.ratedOn, $1.createdAt ?? "", $1.id) }
        var out: [Month] = []
        // where each season's episodes sit in the month being filled
        var runs: [String: Int] = [:], scores: [String: [Int]] = [:]
        for e in es {
            let m = String(e.ratedOn.prefix(7))
            if out.last?.id != m { out.append(Month(id: m, logs: [])); runs = [:]; scores = [:] }
            let at = out.count - 1
            guard let p = PartID(e.workId) else {
                out[at].logs.append(Log(entry: e, workId: e.workId, part: nil, score: e.score)); continue
            }
            guard p.isEpisode else {
                out[at].logs.append(Log(entry: e, workId: p.show, part: "Season \(p.season)", score: e.score)); continue
            }
            scores[p.seasonId, default: []].append(e.score)
            if let i = runs[p.seasonId], let all = scores[p.seasonId] {
                out[at].logs[i].count = all.count
                out[at].logs[i].part = "\(all.count) episodes of S\(p.season)"
                out[at].logs[i].score = Int((Double(all.reduce(0, +)) / Double(all.count)).rounded())
            } else {
                runs[p.seasonId] = out[at].logs.count
                out[at].logs.append(Log(entry: e, workId: p.show, part: "S\(p.season) E\(p.episode ?? 0)", score: e.score))
            }
        }
        return out
    }

    /// a year of the Journal as twelve bars. Finished means finished, as Home's month counts it:
    /// whole things, not what you gave up on, nor what you'd seen before you joined.
    public struct YearBars: Sendable, Equatable {
        public var year: String
        /// January first
        public var months: [Int]
        public var total: Int { months.reduce(0, +) }
    }

    /// the years with anything in the Journal, newest first
    public static func years(_ s: Snapshot) -> [String] {
        Set((s.mine + s.myParts).filter { $0.context?["before"]?.bool != true }.map { String($0.ratedOn.prefix(4)) }).sorted(by: >)
    }

    public static func bars(_ s: Snapshot, year: String, kind: Kind? = nil) -> YearBars {
        var months = Array(repeating: 0, count: 12)
        for e in s.mine where e.ratedOn.hasPrefix(year) && !e.gaveUp && e.context?["before"]?.bool != true {
            if let kind, (e.work?.kind ?? s.work(e.workId)?.kind ?? Kind(id: e.workId)) != kind { continue }
            if let m = Int(e.ratedOn.dropFirst(5).prefix(2)), (1...12).contains(m) { months[m - 1] += 1 }
        }
        return YearBars(year: year, months: months)
    }

    /// a log that isn't your first of that thing ("↻ again")
    public static func isAgain(_ e: Entry, in s: Snapshot) -> Bool {
        (PartID.isPart(e.workId) ? s.myParts : s.mine).contains {
            $0.workId == e.workId && $0.id != e.id && ($0.ratedOn, $0.createdAt ?? "") < (e.ratedOn, e.createdAt ?? "")
        }
    }

    /// the word for not finishing, if it was ("Didn't finish")
    public static func dnfWord(_ e: Entry) -> String? {
        guard case .object(let o)? = e.context else { return nil }
        return o.values.compactMap(\.string).first { Taste.dnfWords.contains($0) }
    }

    // MARK: Ranked

    /// your saved order for a kind, if there is one
    public static func savedOrder(_ s: Snapshot, kind: Kind) -> (listId: String, items: [String])? {
        guard let t = s.topLists.first(where: { $0.owner == s.me.id && $0.name == Rank.listName(kind) }) else { return nil }
        return (t.id, s.topItems.filter { $0.topListId == t.id }.sorted { $0.rank < $1.rank }.map(\.workId))
    }

    /// the order shown: saved order, only what's still in your archive, then anything not
    /// placed yet, by score and then newest
    public static func ranked(_ s: Snapshot, kind: Kind) -> (placed: [String], unplaced: [String]) {
        let archive = Set(Rank.seed(s, kind: kind))
        guard let saved = savedOrder(s, kind: kind), !saved.items.isEmpty else { return ([], Rank.seed(s, kind: kind)) }
        let placed = saved.items.filter { archive.contains($0) }
        return (placed, Rank.unplaced(s, kind: kind, order: placed))
    }

    /// where a row held at `top` (its top edge, from the top of the list) belongs
    public static func slot(top: Double, row: Double, count: Int) -> Int {
        guard count > 0, row > 0 else { return 0 }
        return max(0, min(count - 1, Int(((top + row / 2) / row).rounded(.down))))
    }
    /// the order with one thing taken out and put at a new place, the rest closing up
    public static func moved(_ order: [String], _ id: String, to: Int) -> [String] {
        var out = order.filter { $0 != id }
        guard out.count < order.count else { return order }
        out.insert(id, at: max(0, min(to, out.count)))
        return out
    }
}
