import Foundation

// Library: Up next (what you mean to get to, and what you're in the middle of), Journal
// (every log, by month) and Ranked (your order per kind). From renderShelf, paintDiary and
// cabinetRows in index.html.

public enum Library {
    /// Up next "when" filter (P.when)
    public enum When: String, CaseIterable, Sendable { case all, out, now, soon, mine }

    /// your list in the order you put it in; the newest first until you've moved one
    public static func arranged(_ s: Snapshot) -> [ListItem] {
        guard s.upNext.contains(where: { $0.position != nil }) else { return s.upNext }
        return s.upNext.sorted { ($0.position ?? .max, $1.addedAt ?? "") < ($1.position ?? .max, $0.addedAt ?? "") }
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

    /// `onMine` says whether a title streams on one of your services ("On your services")
    public static func filter(_ rows: [Work], kind: Kind?, when: When, in s: Snapshot, today: String, onMine: (String) -> Bool = { _ in false }) -> [Work] {
        rows.filter { w in
            guard kind == nil || w.kind == kind else { return false }
            let soon = (w.release ?? "") > today, on = s.myNow(w.id) != nil
            switch when {
            case .all: return true
            case .out: return !soon && !on
            case .now: return on
            case .soon: return soon
            case .mine: return onMine(w.id)
            }
        }
    }

    /// Up next's top line (heroHTML): what you're in the middle of, what's ready, or caught up
    public static func headline(_ rows: [Work], kind: Kind?, in s: Snapshot, today: String) -> String {
        let on = rows.filter { s.myNow($0.id) != nil }
        let ready = rows.filter { !s.logged($0.id) && !(($0.release ?? "") > today) && s.myNow($0.id) == nil }
        let soon = rows.filter { ($0.release ?? "") > today }.count
        if !on.isEmpty { return "You're in the middle of \(on.count == 1 ? on[0].title : "\(on.count) things"). Finish one?" }
        if ready.count >= 2 {
            let what = kind.map { $0.plural.lowercased() } ?? (Set(ready.map(\.kind)).count == 1 ? ready[0].kind.plural.lowercased() : "things")
            return "\(ready.count) \(what) ready to go."
        }
        if let r = ready.first { return "Next up: \(r.title)." }
        return "All caught up." + (soon > 0 ? " \(soon) still to come out." : "")
    }

    // MARK: Journal

    public struct Month: Identifiable, Sendable {
        /// "2026-12"
        public var id: String
        public var entries: [Entry]
        public init(id: String, entries: [Entry]) { self.id = id; self.entries = entries }
    }

    /// every log of a whole thing, newest first, by month; a search reads title and maker
    public static func journal(_ s: Snapshot, kind: Kind?, query: String = "") -> [Month] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let es = s.mine.filter { e in
            guard !PartID.isPart(e.workId), e.context?["before"]?.bool != true else { return false }
            let w = e.work ?? s.work(e.workId)
            if let kind, (w?.kind ?? Kind(id: e.workId)) != kind { return false }
            if !q.isEmpty { return [w?.title ?? "", w?.creator ?? ""].joined(separator: " ").lowercased().contains(q) }
            return true
        }
        .sorted { ($0.ratedOn, $0.createdAt ?? "") > ($1.ratedOn, $1.createdAt ?? "") }
        var out: [Month] = []
        for e in es {
            let m = String(e.ratedOn.prefix(7))
            if out.last?.id == m { out[out.count - 1].entries.append(e) } else { out.append(Month(id: m, entries: [e])) }
        }
        return out
    }

    /// a log that isn't your first of that thing ("↻ again")
    public static func isAgain(_ e: Entry, in s: Snapshot) -> Bool {
        s.mine.contains { $0.workId == e.workId && $0.id != e.id && ($0.ratedOn, $0.createdAt ?? "") < (e.ratedOn, e.createdAt ?? "") }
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
}
