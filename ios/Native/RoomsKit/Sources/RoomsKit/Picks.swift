import Foundation

// Home and Lists: what to ask about, what to suggest, and which lists to put in front of
// you. Ported from index.html: staleNow, roomPicks and homePicks, listsPool, listRecs,
// listWhys and ROOMS_STACKS. The sums stay here, away from SwiftUI, so they can be tested.

// MARK: taste

extension Entry {
    /// "Didn't finish", "Dropped it" or "Walked out" anywhere in the context (dnfOf)
    public var gaveUp: Bool {
        guard case .object(let o)? = context else { return false }
        return o.values.contains { v in v.string.map { Taste.dnfWords.contains($0) } ?? false }
    }
    /// brought in or logged with no day of its own: seen before you joined, whenever that was
    public var seenBefore: Bool { context?["before"]?.bool == true }
    /// a score as taste: giving up counts as at most two stars (tasteScore)
    public var tasteScore: Int { gaveUp ? min(score, 4) : score }
}

public enum Taste {
    public static let dnfWords = ["Didn't finish", "Dropped it", "Walked out"]

    /// how alike two people's scores move, pulled towards a little alike when they share
    /// few things (corr)
    public static func corr(_ a: [String: Int], meanA: Double, _ b: [String: Int], meanB: Double) -> Double {
        var dot = 0.0, na = 0.0, nb = 0.0, n = 0.0
        for (id, x) in a {
            guard let y = b[id] else { continue }
            let dx = Double(x) - meanA, dy = Double(y) - meanB
            dot += dx * dy; na += dx * dx; nb += dy * dy; n += 1
        }
        let r = na > 0 && nb > 0 ? dot / (na * nb).squareRoot() : 0
        return n / (n + 6) * r + 6 / (n + 6) * 0.15
    }

    /// out later than today, or dated a year that hasn't come yet (isSoon, unreleased)
    public static func unreleased(_ w: Work, today: String) -> Bool {
        if let r = w.release, !r.isEmpty, r > today { return true }
        if let y = Int(w.year ?? ""), let now = Int(today.prefix(4)), y > now { return true }
        return false
    }
}

extension Snapshot {
    /// everyone you share a room with or follow, not you (friendSet)
    public var friendIds: Set<String> {
        var s = Set(follows.filter { $0.follower == me.id }.map(\.followee))
        s.formUnion(roomMembers.map(\.userId))
        s.remove(me.id)
        return s
    }
    public func members(of roomId: String) -> [String] {
        var seen = Set<String>()
        return roomMembers.filter { $0.roomId == roomId }.map(\.userId).filter { seen.insert($0).inserted }
    }
    /// your latest score on a whole work, or 0 (myScoreOf)
    public func myScore(_ workId: String) -> Int { myEntry(workId)?.score ?? 0 }
}

// MARK: finished it?

public enum Stale {
    /// how long something can sit before Home asks (STALE_DAYS)
    public static func days(_ k: Kind) -> Int {
        switch k { case .film: 3; case .tv: 21; case .book: 21; case .game: 30 }
    }

    /// the one thing you're on that has sat longest past its time, unless you said not yet
    /// in the last week (the owner's call; the web app's staleNow waits a fortnight)
    public static func now(_ s: Snapshot, today: String, snoozed: [String: Date] = [:], at: Date = Date()) -> Now? {
        guard let t = dayNo(today) else { return nil }
        return s.nows.filter { n in
            guard n.userId == s.me.id, !PartID.isPart(n.workId), let w = n.work ?? s.work(n.workId) else { return false }
            guard let last = dayNo(String((n.updatedAt ?? n.startedOn ?? "").prefix(10))) else { return false }
            if let z = snoozed[n.workId], at.timeIntervalSince(z) < 7 * 86400 { return false }
            return t - last >= days(w.kind)
        }
        .min { ($0.updatedAt ?? "") < ($1.updatedAt ?? "") }
    }

    /// days since 1970 for a yyyy-MM-dd, whatever the time zone
    static func dayNo(_ s: String) -> Int? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let d = cal.date(from: c) else { return nil }
        return Int((d.timeIntervalSince1970 / 86400).rounded())
    }
}

extension Now {
    /// moved in the last fortnight: any longer and it isn't "right now"
    public func recent(today: String) -> Bool {
        guard let t = Stale.dayNo(today), let d = Stale.dayNo(String((updatedAt ?? startedOn ?? "").prefix(10))) else { return false }
        return t - d <= 14
    }
}

// MARK: For you

public struct Pick: Identifiable, Hashable, Sendable {
    public var work: Work
    public var roomId: String
    /// what suits the whole room: the average leaning on the least happy person
    public var group: Double
    /// what you'd likely give it, 1...10; nil when you've scored it
    public var mine: Double?
    /// who gave it four stars or more
    public var fans: [String]
    public var unseen: Int
    /// how close each person who scored it is to you
    public var near: [String: Double]
    /// how many things you've both scored, for each of them
    public var shared: [String: Int] = [:]
    public var id: String { work.id }

    /// your closest fan and how close, as a percentage; no percentage until you share three,
    /// as on their page (People.match)
    public func closest(me: String) -> (id: String, match: Int?)? {
        guard let f = fans.filter({ $0 != me }).max(by: { (near[$0] ?? 0) < (near[$1] ?? 0) }) else { return nil }
        guard shared[f] ?? 0 >= People.shareAtLeast else { return (f, nil) }
        return (f, max(0, min(99, Int((50 + 50 * (near[f] ?? 0)).rounded()))))
    }
    /// how many more loved it than the closest
    public func others(me: String) -> Int { max(0, fans.filter { $0 != me }.count - 1) }
    /// "4★", "3½★"
    public var likely: String { Score.label(max(1, min(10, Int((mine ?? 0).rounded())))) }
}

public enum Picks {
    /// what's most likely to suit everyone in a room, five at most (roomPicks, every kind)
    public static func room(_ s: Snapshot, roomId: String, today: String) -> [Pick] {
        Array(all(s, roomId: roomId, today: today, forMe: false).prefix(5))
    }

    /// everything somebody in the room loved, best for the room first. For the room, half of
    /// it can't have seen it; for you, it's only that you haven't
    static func all(_ s: Snapshot, roomId: String, today: String, forMe: Bool) -> [Pick] {
        let ids = s.members(of: roomId)
        guard ids.count >= 2 else { return [] }
        let idSet = Set(ids)
        // each person's latest score on each whole thing
        var latest: [String: Entry] = [:]
        for e in s.tasteEntries where idSet.contains(e.userId) && !PartID.isPart(e.workId) {
            let k = e.userId + "|" + e.workId
            // the newest by when it was made, then the day, then the id (newestFirst)
            if let had = latest[k], (had.createdAt ?? "", had.ratedOn, had.id) >= (e.createdAt ?? "", e.ratedOn, e.id) { continue }
            latest[k] = e
        }
        var scores: [String: [String: Int]] = Dictionary(uniqueKeysWithValues: ids.map { ($0, [:]) })
        for e in latest.values { scores[e.userId]?[e.workId] = e.tasteScore }
        var mean: [String: Double] = [:]
        for u in ids {
            let v = Array(scores[u]!.values)
            mean[u] = v.isEmpty ? 7 : Double(v.reduce(0, +)) / Double(v.count)
        }
        var sim: [String: Double] = [:]
        for a in ids { for b in ids where a < b {
            let r = Taste.corr(scores[a]!, meanA: mean[a]!, scores[b]!, meanB: mean[b]!)
            sim[a + "|" + b] = r; sim[b + "|" + a] = r
        } }
        let cands = Set(latest.values.filter { $0.score >= 8 && !$0.gaveUp }.map(\.workId))
        var out: [Pick] = []
        for id in cands.sorted() {
            guard let w = s.work(id) ?? latest.values.first(where: { $0.workId == id })?.work,
                  !w.title.isEmpty, !PartID.isPart(id), !Taste.unreleased(w, today: today) else { continue }
            let seen = ids.filter { scores[$0]![id] != nil }
            let unseen = ids.count - seen.count
            if forMe { guard scores[s.me.id] != nil, scores[s.me.id]?[id] == nil else { continue } }
            else { guard unseen >= max(1, Int((Double(ids.count) / 2).rounded(.up))) else { continue } }
            let each = ids.map { u in guess(u, id, seen: seen, scores: scores, mean: mean, sim: sim) }
            let avg = each.reduce(0, +) / Double(each.count), low = each.min() ?? 0
            let mine: Double? = scores[s.me.id]?[id] == nil ? ids.firstIndex(of: s.me.id).map { each[$0] } : nil
            var near: [String: Double] = [:]
            var shared: [String: Int] = [:]
            for u in seen {
                near[u] = sim[s.me.id + "|" + u] ?? 0
                shared[u] = scores[u]!.keys.filter { scores[s.me.id]?[$0] != nil }.count
            }
            out.append(Pick(work: w, roomId: roomId, group: 0.6 * avg + 0.4 * low, mine: mine,
                            fans: seen.filter { scores[$0]![id]! >= 8 }, unseen: unseen, near: near, shared: shared))
        }
        return out.sorted { ($0.group, $1.work.id) > ($1.group, $0.work.id) }
    }

    /// someone's score, or a guess from the people whose scores move with theirs
    static func guess(_ u: String, _ id: String, seen: [String], scores: [String: [String: Int]],
                      mean: [String: Double], sim: [String: Double]) -> Double {
        if let v = scores[u]![id] { return Double(v) }
        var num = 0.0, den = 0.0
        for v in seen {
            let w = max(0, sim[u + "|" + v] ?? 0)
            num += w * (Double(scores[v]![id]!) - mean[v]!); den += w
        }
        let lean = den >= 0.2 ? num / den
            : 0.3 * seen.reduce(0.0) { $0 + Double(scores[$1]![id]!) - mean[$1]! } / Double(seen.count)
        return max(1, min(10, mean[u]! + lean))
    }

    /// Home's three: what your people loved that you'd likely give three stars or more,
    /// across your rooms, with one you're partway through a list for coming in second
    /// (homePicks). `without` is what Home already shows further up
    public static func home(_ s: Snapshot, today: String, whys: [String: ListWhy] = [:], without: Set<String> = []) -> [Pick] {
        let rooms = s.rooms.filter { s.members(of: $0.id).count > 1 }.prefix(4)
        let all = rooms.flatMap { self.all(s, roomId: $0.id, today: today, forMe: true) }.filter { !without.contains($0.work.id) }
        var best: [String: Pick] = [:]
        for x in all {
            guard let m = x.mine, !x.fans.isEmpty, !s.logged(x.work.id), s.myNow(x.work.id) == nil else { continue }
            if let had = best[x.work.id], (had.mine ?? 0) >= m { continue }
            best[x.work.id] = x
        }
        var top = Array(best.values.filter { ($0.mine ?? 0) >= 6 }
            .sorted { ($0.mine ?? 0, $1.work.id) > ($1.mine ?? 0, $0.work.id) }.prefix(3))
        guard !top.isEmpty else { return [] }
        let next = all.filter { x in whys[x.work.id]?.next == true && (x.mine ?? 0) >= 6 && !s.logged(x.work.id)
            && s.myNow(x.work.id) == nil && !top.contains { $0.work.id == x.work.id } }
            .max { ($0.mine ?? 0) < ($1.mine ?? 0) }
        if let nx = next, !top.contains(where: { whys[$0.work.id]?.next == true }) {
            if top.count >= 3 { top.removeLast() }
            top.insert(nx, at: min(1, top.count))
        }
        return top
    }
}

// MARK: lists

/// A list as Lists shows it: one somebody made, or one of Rooms' own.
public struct ListCard: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable { case yours, friends, popular }
    public var id: String
    public var title: String
    public var note: String?
    /// "rooms" for Rooms' own
    public var owner: String
    public var curated: Bool
    public var items: [ThemeListItem]
    public var likes: [String]
    public var saved: Bool = false
    public var ranked: Bool = false
    public var open: Bool = false
    public var due: String?
    public var updatedAt: String?
    public var src: Source = .popular
    public var workIds: [String] { items.map(\.workId) }

    public init(id: String, title: String, note: String?, owner: String, curated: Bool, items: [ThemeListItem], likes: [String]) {
        self.id = id; self.title = title; self.note = note; self.owner = owner; self.curated = curated; self.items = items; self.likes = likes
    }

    public init(_ l: ThemeList, in s: Snapshot) {
        self.init(id: l.id, title: l.title, note: l.note, owner: l.owner, curated: false, items: s.items(of: l),
                  likes: s.themeLikes.filter { $0.listId == l.id }.map(\.userId))
        ranked = l.ranked; open = l.open; due = l.due; updatedAt = l.updatedAt
        saved = s.savedLists.contains(l.id) && l.owner != s.me.id
    }

    /// how many of its things you've logged
    public func seen(_ s: Snapshot) -> Int { workIds.filter { s.logged($0) }.count }
    /// "picked by Print Run", "yours", or the maker's handle
    public func by(_ s: Snapshot) -> String {
        curated ? "picked by Print Run" : owner == s.me.id ? "yours" : s.person(owner)?.handle ?? "someone"
    }
    /// what you haven't logged and haven't put on Up next
    public func unseen(_ s: Snapshot) -> [String] { workIds.filter { !s.logged($0) && !s.inUpNext($0) } }
    /// the first thing on it you haven't logged
    public func next(_ s: Snapshot) -> String? { workIds.first { !s.logged($0) } }
    /// its end date has gone by
    public func ended(_ today: String = Stamp.today()) -> Bool { due.map { $0 < today } ?? false }
    /// whether its things carry their numbers: ones with an order, and Print Run's own
    public var numbered: Bool { ranked || curated }
    /// where the next thing added goes: past the last one, wherever the gaps are
    public var nextPosition: Int { max(items.count, (items.compactMap(\.position).max() ?? -1) + 1) }
    /// what has to move for the run to sit in this order
    public func moves(to order: [String]) -> [String: Int] {
        var out: [String: Int] = [:]
        for (n, id) in order.enumerated() where items.first(where: { $0.workId == id })?.position != n { out[id] = n }
        return out
    }
}

/// a reason a title is next for you, from a list it's on
public struct ListWhy: Hashable, Sendable {
    public var listId: String
    public var text: String
    public var next: Bool
    public var rank: Double
}

public struct ListRec: Identifiable, Hashable, Sendable {
    public var list: ListCard
    public var score: Double
    public var seen: Int
    public var why: String
    public var id: String { list.id }
    public var count: Int { list.items.count }
}

public enum Lists {
    /// every list Lists can show: yours and the ones you saved, your people's, then the
    /// popular ones (most liked, then the latest), Rooms' own among them (listsPool, stacksFor)
    public static func pool(_ s: Snapshot, curated: [ListCard] = []) -> [ListCard] {
        let friends = s.friendIds
        let all = s.themeLists.map { ListCard($0, in: s) }
        let yours = all.filter { $0.owner == s.me.id || $0.saved }
        let theirs = all.filter { friends.contains($0.owner) }
        let made = all.filter { !$0.items.isEmpty }
            .sorted { ($0.likes.count, $0.updatedAt ?? "") > ($1.likes.count, $1.updatedAt ?? "") }
        let picked = curated.filter { !$0.items.isEmpty }
        let popular = made.count < 6 && !s.isDemo ? picked + made : made + picked
        var had = Set<String>(), out: [ListCard] = []
        for (src, ls) in [(ListCard.Source.yours, yours), (.friends, theirs), (.popular, popular)] {
            for var l in ls where had.insert(l.id).inserted { l.src = src; out.append(l) }
        }
        return out
    }

    /// lists worth suggesting: full of what you rate highly, made by a friend, or liked;
    /// never yours, one you've finished or one that's ended (listRecs)
    public static func recs(_ s: Snapshot, pool: [ListCard], today: String = Stamp.today()) -> [ListRec] {
        let friends = s.friendIds
        var out: [ListRec] = []
        for l in pool where l.owner != s.me.id && !l.saved && !l.ended(today) {
            let ids = l.workIds
            guard ids.count >= 3 else { continue }
            var sc = 0.0, best = 0, why: String?, seen = 0
            for id in ids {
                if s.logged(id) { seen += 1 }
                let m = s.myScore(id)
                if m >= 8 { sc += Double(m - 6); if m > best { best = m; why = id } } else if m > 0 && m <= 4 { sc -= 1.5 }
            }
            if seen == ids.count { continue }
            let pal = friends.contains(l.owner)
            if pal { sc += 2 }
            sc += min(2, Double(l.likes.count) * 0.4)
            if l.curated { sc += 0.2 }
            let text: String
            if let id = why, let t = s.work(id)?.title { text = "Because you gave \(t) \(Score.label(best))" }
            else if pal { text = "\(s.person(l.owner)?.handle ?? "someone") made it" }
            else if !l.likes.isEmpty { text = "♥ \(l.likes.count) \(l.likes.count == 1 ? "person likes" : "people like") it" }
            else if l.curated { text = "A good place to start" }
            else { text = "New lately" }
            out.append(ListRec(list: l, score: sc, seen: seen, why: text))
        }
        return Array(out.enumerated().sorted { ($0.element.score, -$0.offset) > ($1.element.score, -$1.offset) }.map(\.element).prefix(8))
    }

    /// the run you're closest to finishing: fewest to go, then furthest through. Yours, ones you
    /// saved, your people's and Print Run's own; someone else's only once you're two in
    public static func toFinish(_ s: Snapshot, pool: [ListCard], today: String = Stamp.today()) -> ListCard? {
        let friends = s.friendIds
        var best: (list: ListCard, left: Int, through: Double)?
        for l in pool where !l.ended(today) && l.items.count >= 2 {
            let yours = l.owner == s.me.id || l.saved
            guard yours || l.curated || friends.contains(l.owner) else { continue }
            let seen = l.seen(s), left = l.items.count - seen
            guard left > 0, seen >= (yours ? 1 : 2) else { continue }
            let through = Double(seen) / Double(l.items.count)
            if let b = best, (b.left, -b.through) <= (left, -through) { continue }
            best = (l, left, through)
        }
        return best?.list
    }

    /// why a title might be next for you, from the lists it's on (listWhys)
    public static func whys(_ s: Snapshot, pool: [ListCard]) -> [String: ListWhy] {
        let friends = s.friendIds
        var why: [String: ListWhy] = [:]
        for l in pool {
            let ids = l.workIds, seen = ids.filter { s.logged($0) }.count
            let by = l.curated ? "Print Run's" : l.owner == s.me.id ? "your" : (s.person(l.owner)?.handle ?? "someone") + "'s"
            for id in ids where !s.logged(id) {
                let r: ListWhy?
                if seen >= 2 { r = ListWhy(listId: l.id, text: "Next in \(l.title) · you've seen \(seen) of \(ids.count)", next: true, rank: 3 + Double(seen) / Double(ids.count)) }
                else if friends.contains(l.owner) { r = ListWhy(listId: l.id, text: "In \(by) run \(l.title)", next: false, rank: 2) }
                else if l.owner == s.me.id { r = ListWhy(listId: l.id, text: "On your run \(l.title)", next: false, rank: 1.5) }
                else { r = nil }
                if let r, (why[id]?.rank ?? -1) < r.rank { why[id] = r }
            }
        }
        return why
    }

    /// your people's lists that moved lately, six at most
    public static func fromPeople(_ s: Snapshot, pool: [ListCard]) -> [ListCard] {
        let friends = s.friendIds
        return Array(pool.filter { friends.contains($0.owner) && $0.owner != s.me.id && !$0.items.isEmpty }
            .sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }.prefix(6))
    }

    /// things added in the last week
    public static func addedThisWeek(_ l: ListCard, now: Date = Date()) -> Int {
        let since = now.addingTimeInterval(-7 * 86400)
        return l.items.filter { i in Stamp.date(i.addedAt).map { $0 > since } ?? false }.count
    }

    /// search reads a list's name and note, who made it, and the titles and makers on it
    public static func matches(_ l: ListCard, _ query: String, in s: Snapshot) -> Bool {
        let q = query.lowercased().split(separator: " ").map(String.init)
        guard !q.isEmpty else { return true }
        var hay = [l.title, l.note ?? "", l.curated ? "Rooms Print Run" : s.person(l.owner)?.handle ?? ""]
        for id in l.workIds { if let w = s.work(id) { hay += [w.title, w.creator ?? ""] + w.genres } }
        if let def = Curated.all.first(where: { $0.id == l.id }) { hay += def.items.map(\.title) }
        let text = hay.joined(separator: " · ").lowercased()
        return q.allSatisfy { text.contains($0) }
    }
}

// MARK: Rooms' own lists

/// Lists made by the app, so Popular has something good in it from the first day. The
/// titles are found by name and year the first time they're shown (ROOMS_STACKS).
public struct Curated: Sendable, Identifiable {
    public struct Item: Hashable, Sendable {
        public var kind: Kind; public var title: String; public var year: Int
        public var key: String { "\(kind.rawValue)|\(title)" }
    }
    public var id: String
    public var title: String
    public var note: String
    public var items: [Item]

    /// a list shaped like the ones people make, from whatever has been found
    public func card(found: [String: Work]) -> ListCard {
        ListCard(id: id, title: title, note: note, owner: "rooms", curated: true,
                 items: items.compactMap { found[$0.key] }.map { ThemeListItem(listId: id, workId: $0.id) }, likes: [])
    }

    /// "The Thing" and "thing" are the same title (normT)
    public static func norm(_ t: String) -> String {
        var s = t.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for a in ["the ", "a ", "an "] where s.hasPrefix(a) { s.removeFirst(a.count); break }
        return s.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    /// the demo's own works, matched by name and kind
    public static func find(_ it: Item, among works: [Work]) -> Work? {
        works.first { $0.kind == it.kind && !$0.isPart && norm($0.title) == norm(it.title) }
    }

    /// one title from the sources: the same name within a year, else the same name
    public static func find(_ it: Item, catalog: Catalog) async -> Work? {
        let hits = await catalog.search(it.title, kinds: [it.kind]).hits.filter { $0.kind == it.kind }
        let n = norm(it.title)
        return hits.first { norm($0.title) == n && abs((Int($0.year ?? "") ?? 0) - it.year) <= 1 } ?? hits.first { norm($0.title) == n }
    }

    static func f(_ t: String, _ y: Int) -> Item { Item(kind: .film, title: t, year: y) }
    static func t(_ t: String, _ y: Int) -> Item { Item(kind: .tv, title: t, year: y) }
    static func b(_ t: String, _ y: Int) -> Item { Item(kind: .book, title: t, year: y) }
    static func g(_ t: String, _ y: Int) -> Item { Item(kind: .game, title: t, year: y) }

    public static let all: [Curated] = [
        Curated(id: "rooms:heist", title: "Heist films", note: "One last job. It never is.", items: [f("Heat", 1995), f("Ocean's Eleven", 2001), f("Inside Man", 2006), f("Thief", 1981), f("Baby Driver", 2017), f("Rififi", 1955), f("Hell or High Water", 2016), f("The Italian Job", 1969)]),
        Curated(id: "rooms:flight", title: "Books for a long flight", note: "Page-turners that make eleven hours go in four.", items: [b("Project Hail Mary", 2021), b("The Martian", 2011), b("The Secret History", 1992), b("Gone Girl", 2012), b("Circe", 2018), b("The Thursday Murder Club", 2020), b("Station Eleven", 2014)]),
        Curated(id: "rooms:gamefilm", title: "Games that feel like a film", note: "Put the controller down and you'd swear you were watching something.", items: [g("The Last of Us", 2013), g("Red Dead Redemption 2", 2018), g("Uncharted 2: Among Thieves", 2009), g("Death Stranding", 2019), g("Alan Wake 2", 2023), g("Firewatch", 2016)]),
        Curated(id: "rooms:oneMore", title: "One more episode", note: "You said you'd go to bed an hour ago.", items: [t("Breaking Bad", 2008), t("Severance", 2022), t("Succession", 2018), t("The Bear", 2022), t("Line of Duty", 2012), t("Mindhunter", 2017), t("Stranger Things", 2016)]),
        Curated(id: "rooms:cry", title: "The ones that made us cry", note: "Tissues within reach.", items: [f("Up", 2009), f("Aftersun", 2022), f("Past Lives", 2023), f("Grave of the Fireflies", 1988), f("Coco", 2017), f("Manchester by the Sea", 2016), f("The Iron Giant", 1999)]),
        Curated(id: "rooms:cosy", title: "Cosy games", note: "Low stakes, warm drinks.", items: [g("Stardew Valley", 2016), g("Animal Crossing: New Horizons", 2020), g("A Short Hike", 2019), g("Unpacking", 2021), g("Spiritfarer", 2020), g("Dorfromantik", 2022)]),
        Curated(id: "rooms:talked", title: "Books everyone's talking about", note: "So you can join in.", items: [b("Tomorrow, and Tomorrow, and Tomorrow", 2022), b("Lessons in Chemistry", 2022), b("Demon Copperhead", 2022), b("Fourth Wing", 2023), b("James", 2024), b("Intermezzo", 2024)]),
        Curated(id: "rooms:comfort", title: "Comfort TV", note: "Seen it ten times. Watching it again.", items: [t("Friends", 1994), t("Parks and Recreation", 2009), t("Gilmore Girls", 2000), t("Brooklyn Nine-Nine", 2013), t("The Office", 2005), t("Schitt's Creek", 2015), t("Ted Lasso", 2020)]),
        Curated(id: "rooms:mind", title: "Mind-benders", note: "Watch closely. Then watch again.", items: [f("Inception", 2010), f("Memento", 2000), f("Primer", 2004), f("Arrival", 2016), f("Coherence", 2013), f("Predestination", 2014), f("Mulholland Drive", 2001)]),
        Curated(id: "rooms:scary", title: "Scary, but good", note: "Lights on. Or off, if you're brave.", items: [f("Hereditary", 2018), f("The Thing", 1982), f("Get Out", 2017), f("The Babadook", 2014), f("It Follows", 2014), f("The Witch", 2015), f("Alien", 1979)]),
        Curated(id: "rooms:readwatch", title: "Read it, then watch it", note: "The book first. Then argue about the adaptation.", items: [b("Dune", 1965), f("Dune", 2021), b("Normal People", 2018), t("Normal People", 2020), b("The Shining", 1977), f("The Shining", 1980)]),
        Curated(id: "rooms:weekend", title: "Games you can finish in a weekend", note: "Start Friday, done by Sunday.", items: [g("Portal", 2007), g("Journey", 2012), g("Inside", 2016), g("What Remains of Edith Finch", 2017), g("Gris", 2018), g("Celeste", 2018)]),
        Curated(id: "rooms:animated", title: "Animated, for grown-ups", note: "Not just for kids. Sometimes not for kids at all.", items: [f("Spirited Away", 2001), f("Persepolis", 2007), f("Anomalisa", 2015), f("Fantastic Mr. Fox", 2009), f("Spider-Man: Into the Spider-Verse", 2018), f("Waltz with Bashir", 2008)]),
        Curated(id: "rooms:short", title: "Short books, big feelings", note: "Done in an afternoon. Stays for years.", items: [b("Small Things Like These", 2021), b("Of Mice and Men", 1937), b("The Old Man and the Sea", 1952), b("Convenience Store Woman", 2016), b("Giovanni's Room", 1956), b("Breakfast at Tiffany's", 1958)]),
        Curated(id: "rooms:limited", title: "Limited series, no filler", note: "A beginning, a middle and an ending.", items: [t("Chernobyl", 2019), t("Band of Brothers", 2001), t("Mare of Easttown", 2021), t("The Queen's Gambit", 2020), t("Baby Reindeer", 2024), t("Adolescence", 2025)]),
        Curated(id: "rooms:rpg", title: "Hundred-hour worlds", note: "Clear your calendar.", items: [g("The Witcher 3: Wild Hunt", 2015), g("Elden Ring", 2022), g("Baldur's Gate 3", 2023), g("The Elder Scrolls V: Skyrim", 2011), g("Persona 5 Royal", 2019), g("Mass Effect 2", 2010)]),
    ]
}
