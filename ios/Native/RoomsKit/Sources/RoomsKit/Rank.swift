import Foundation

// Ranked: your own order of everything you've finished, one per kind. Ported from
// index.html: ensureMyRank (a top_list called "rank:film" and so on, seeded from your
// scores), rankInsert (placed by asking which you like more, only against things you gave
// the same stars), sharpenRank (ten questions about neighbours), derivedScore and
// showsFromParts (a show you only rated seasons or episodes of stands in at their average).

/// your answer to "Which do you like more?"
public enum RankAnswer: Sendable, Equatable {
    /// the one being placed
    case first
    /// the one it's up against
    case second
    /// "Skip · place it by my rating", or "Leave it where it was"
    case skip
    /// the sheet went away: place nothing
    case stop
}

public enum Rank {
    public static func listName(_ k: Kind) -> String { "rank:" + k.rawValue }

    /// the show a season or episode belongs to
    static func showOf(_ id: String) -> String { PartID(id)?.show ?? id }

    /// the average of a show's seasons: a season's own score, else its episodes' average
    public static func derivedScore(_ parts: [Entry], showId: String) -> Double? {
        var latest: [String: Entry] = [:]
        for e in parts where PartID.isPart(e.workId) && showOf(e.workId) == showId {
            if let had = latest[e.workId], (had.createdAt ?? "", had.ratedOn, had.id) >= (e.createdAt ?? "", e.ratedOn, e.id) { continue }
            latest[e.workId] = e
        }
        var own: [String: Double] = [:], eps: [String: [Double]] = [:]
        for (id, e) in latest {
            guard let p = PartID(id) else { continue }
            if p.isEpisode { eps[p.seasonId, default: []].append(Double(e.score)) } else { own[id] = Double(e.score) }
        }
        let seasons = Set(own.keys).union(eps.keys)
        let vals = seasons.compactMap { s -> Double? in
            if let o = own[s] { return o }
            guard let es = eps[s], !es.isEmpty else { return nil }
            return es.reduce(0, +) / Double(es.count)
        }
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    /// shows you only ever rated parts of, at their average, with the day of the newest
    public static func showsFromParts(_ s: Snapshot) -> [(id: String, score: Double, on: String)] {
        var out: [(id: String, score: Double, on: String)] = []
        for e in s.myParts {
            let sid = showOf(e.workId)
            guard !out.contains(where: { $0.id == sid }), s.work(sid) != nil, let d = derivedScore(s.myParts, showId: sid) else { continue }
            let last = s.myParts.filter { showOf($0.workId) == sid }.map(\.ratedOn).max() ?? ""
            out.append((sid, d, last))
        }
        return out
    }

    /// what you gave it: your own score, else what its seasons come to
    public static func scoreOf(_ s: Snapshot, _ id: String) -> Double? {
        if let e = s.mine.first(where: { $0.workId == id }) { return Double(e.score) }
        return derivedScore(s.myParts, showId: id)
    }

    /// every score at once: asking one at a time reads your whole log each time
    public static func scores(_ s: Snapshot) -> [String: Double] {
        var out: [String: Double] = [:]
        for e in s.mine where out[e.workId] == nil { out[e.workId] = Double(e.score) }
        for (show, parts) in Dictionary(grouping: s.myParts, by: { showOf($0.workId) }) where out[show] == nil {
            if let d = derivedScore(parts, showId: show) { out[show] = d }
        }
        return out
    }

    /// logged only as "just me": kept out of an order your rooms can read (onlyMine)
    public static func onlyMine(_ s: Snapshot, _ id: String) -> Bool {
        let es = s.mine.filter { $0.workId == id }
        return !es.isEmpty && es.allSatisfy { $0.private == true }
    }

    /// in the archive at all: logged, or a show you rated parts of
    public static func inArchive(_ s: Snapshot, _ id: String) -> Bool {
        s.mine.contains { $0.workId == id } || showsFromParts(s).contains { $0.id == id }
    }

    /// the first order: best score first, then the most recent
    public static func seed(_ s: Snapshot, kind: Kind) -> [String] {
        let shared = Set(s.mine.filter { $0.private != true }.map(\.workId))
        var rows: [(id: String, score: Double, on: String)] = s.mine
            .filter { ($0.work?.kind ?? Kind(id: $0.workId)) == kind && shared.contains($0.workId) }
            .map { ($0.workId, Double($0.score), $0.ratedOn) }
        if kind == .tv { rows += showsFromParts(s) }
        rows.sort { ($0.score, $0.on) > ($1.score, $1.on) }
        var seen = Set<String>()
        return rows.map(\.id).filter { seen.insert($0).inserted }
    }

    /// what's in your archive of a kind and not in the order yet
    public static func unplaced(_ s: Snapshot, kind: Kind, order: [String]) -> [String] {
        let have = Set(order)
        return seed(s, kind: kind).filter { !have.contains($0) }
    }

    /// Where a thing goes. Your stars put it in place; only the things you gave the same
    /// stars are asked about, starting in the middle of them, four questions at most. Gives
    /// the new order, or nil to change nothing.
    public static func insert(_ workId: String, into order: [String], in s: Snapshot, again: Bool = false,
                              ask: (String, String) async -> RankAnswer) async -> [String]? {
        if onlyMine(s, workId) { return nil }
        let was = order.firstIndex(of: workId)
        let items = order.filter { $0 != workId }
        if items.isEmpty { return [workId] }
        let all = scores(s), mine = all[workId]
        var lo = items.count
        if let m = mine, let i = items.firstIndex(where: { (all[$0] ?? .infinity) < m }) { lo = i }
        let same = mine == nil ? [] : items.indices.filter { all[items[$0]] == mine }
        if !same.isEmpty {
            var asked = 0
            func q(_ j: Int) async -> RankAnswer { asked += 1; return await ask(workId, items[same[j]]) }
            let k = same.count / 2
            let first = await q(k)
            switch first {
            case .stop: return nil
            case .skip: if again && was != nil { return nil }
            case .first:
                var top = k, j = k - 1
                while j >= 0 && asked < 4 {
                    let r = await q(j)
                    if r == .stop { return nil }
                    if r == .first { top = j; j -= 1 } else { break }
                }
                lo = same[top]
            case .second:
                var bottom = k, j = k + 1
                while j < same.count && asked < 4 {
                    let r = await q(j)
                    if r == .stop { return nil }
                    if r == .second { bottom = j; j += 1 } else { break }
                }
                lo = same[bottom] + 1
            }
        }
        var out = items
        out.insert(workId, at: min(lo, out.count))
        return out
    }

    /// the neighbours worth asking about next: the closest scores first, never a pair
    /// already answered (sharpenRank)
    public static func sharpenNext(_ order: [String], asked: Set<String>, in s: Snapshot) -> Int? {
        let all = scores(s)
        var best: Int?, gap = Double.infinity
        for i in order.indices.dropLast() where !asked.contains(pairKey(order[i], order[i + 1])) {
            let g = abs((all[order[i]] ?? 0) - (all[order[i + 1]] ?? 0))
            if g < gap { gap = g; best = i }
        }
        return best
    }
    public static func pairKey(_ a: String, _ b: String) -> String { [a, b].sorted().joined(separator: "|") }
    public static let sharpenCount = 10
}

extension Kind {
    /// the kind a work id names: film:1, tv:1:s2
    public init(id: String) { self = Kind(rawValue: String(id.prefix { $0 != ":" })) ?? .film }
}
