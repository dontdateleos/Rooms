import Foundation

// How the Feed is laid out (renderPeople, feedGroups, groupHTML, logLineHTML and likeLine in
// index.html): two or more of your people on the same title is one row with everyone's
// face and score; a run of bare logs by one person folds into a line; anything with words
// or a "loved" stays a full card.

/// one row of the Feed
public enum FeedRow: Identifiable, Sendable {
    case group(FeedGroup)
    /// back-to-back logs by one person with nothing said, up to four
    case line([Entry])
    case card(Entry)

    public var id: String {
        switch self {
        case .group(let g): "g:" + g.key + (g.page > 0 ? ":\(g.page)" : "")
        case .line(let es): "l:" + (es.first?.id ?? "")
        case .card(let e): "c:" + e.id
        }
    }
}

/// everyone on one title (episodes count toward their season)
public struct FeedGroup: Sendable {
    /// the work id, or the season's for episodes
    public var key: String
    /// newest first, one per person: what they gave the thing itself, else their newest episode
    public var entries: [Entry]
    /// everything each of them logged under this title, newest first (a season's episodes)
    public var logs: [Entry]
    /// which forty of the feed it's in: a title can come up again further down
    public var page = 0

    public init(key: String, entries: [Entry], logs: [Entry]? = nil) {
        self.key = key; self.entries = entries; self.logs = logs ?? entries
    }

    /// what one of them makes of it, and the bit of it that's about: their score for the season,
    /// or for the episodes they've scored ("E3", or "4 eps" and the average of them)
    public func given(by e: Entry) -> (score: Int, bit: String?) {
        guard e.workId != key, PartID.isPart(key) else { return (e.score, nil) }
        var had = Set<String>()
        let eps = logs.filter { $0.userId == e.userId && PartID($0.workId)?.isEpisode == true && had.insert($0.workId).inserted }
        guard eps.count > 1 else { return (e.score, PartID(e.workId).flatMap(\.episode).map { "E\($0)" }) }
        return (Int((Double(eps.map(\.score).reduce(0, +)) / Double(eps.count)).rounded()), "\(eps.count) eps")
    }

    /// everyone who said something about it, newest first, one each
    public var sayings: [Entry] {
        var had = Set<String>()
        return logs.filter { !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && had.insert($0.userId).inserted }
    }

    /// the title page this opens
    public var workId: String { PartID.isPart(key) ? PartID.showOf(key) : key }

    /// "rue and ali", "mo, cass and rue", "mo, cass and 3 more"
    public func names(me: String) -> String {
        let who = entries.map { $0.userId == me ? "you" : $0.profile?.handle ?? "someone" }
        return Feed.list(who, max: 3)
    }

    /// "both 4½★", "all 4★", "avg 4★"; nothing when they scored different episodes, which
    /// don't average into anything
    public var scoreLine: String? {
        guard Set(entries.map(\.workId)).count == 1 else { return nil }
        let sc = entries.map(\.score).filter { $0 > 0 }
        guard !sc.isEmpty else { return nil }
        if sc.count == entries.count && sc.allSatisfy({ $0 == sc[0] }) {
            return "\(entries.count == 2 ? "both" : "all") \(Score.label(sc[0]))"
        }
        return "avg " + Score.label(Int((Double(sc.reduce(0, +)) / Double(sc.count)).rounded()))
    }
}

public enum ReactionKind {
    /// the faces you can answer with, a heart first (REACTS in index.html)
    public static let kinds = ["like", "laugh", "wow", "cry"]
    public static func name(_ k: String) -> String {
        switch k { case "laugh": "Funny"; case "wow": "Wow"; case "cry": "Moved"; default: "Love it" }
    }
    static func verb(_ k: String) -> String {
        switch k { case "laugh": "laughed at"; case "wow": "gasped at"; case "cry": "welled up at"; default: "liked" }
    }
    /// a reaction's kind, a missing one being a heart
    public static func kind(_ r: Reaction) -> String { kinds.contains(r.kind ?? "") ? r.kind! : "like" }
}

public enum Feed {
    /// The Friends feed: the people you follow and share rooms with, newest first.
    public static func friendIds(_ s: Snapshot) -> Set<String> {
        var ids = Set(s.follows.filter { $0.follower == s.me.id }.map(\.followee))
        for m in s.roomMembers { ids.insert(m.userId) }
        ids.remove(s.me.id)
        return ids
    }

    /// history, not news: what you told it you loved when you joined, and anything brought in
    /// from another app, never turn up in a feed or a month's awards (isQuiet)
    public static func quiet(_ e: Entry) -> Bool {
        e.context?["before"]?.bool == true || e.context?["imported"]?.bool == true
    }

    /// when a log was posted, as something to sort by
    static func at(_ e: Entry) -> String { e.createdAt ?? e.ratedOn }

    /// whose logs a feed is: a room's people, or everyone you follow and share a room with
    public static func people(_ s: Snapshot, room: String? = nil) -> Set<String> {
        room.map { r in Set(s.roomMembers.filter { $0.roomId == r }.map(\.userId)) } ?? friendIds(s)
    }

    /// What a feed shows: your people's (or a room's, yours included), newest first. `older` is
    /// what was fetched below the snapshot's newest, and `ended` says there's no more to fetch.
    /// Until then nothing is shown from before the oldest log we have, so there's never a gap
    /// that looks like nobody said anything
    public static func entries(_ s: Snapshot, room: String? = nil, older: [Entry] = [], ended: Bool = false) -> [Entry] {
        let who = people(s, room: room)
        let mine = room == nil ? [] : (s.mine + s.myParts).filter { $0.private != true }
        let floor = ended ? nil : bottom(s, older: older)
        var had = Set<String>()
        return (s.feed + older + mine)
            .filter { who.contains($0.userId) && !quiet($0) && (floor == nil || at($0) >= floor!) && had.insert($0.id).inserted }
            .sorted { at($0) > at($1) }
    }

    /// the oldest log we have everything after; nil when we have the lot
    public static func bottom(_ s: Snapshot, older: [Entry]) -> String? {
        if let o = older.map(at).min() { return o }
        return s.feedWhole ? nil : s.feed.map(at).min()
    }

    /// The older logs to keep when the newest are fetched again: none if so much came in that
    /// there'd be a gap between the two, else what's below the new ones (anything taken down
    /// since goes with the rest). `had` is the feed the older ones were under
    public static func keep(_ older: [Entry], under had: [Entry], new s: Snapshot) -> [Entry] {
        guard !older.isEmpty, !s.feedWhole, let floor = s.feed.map(at).min() else { return [] }
        let all = had + older
        guard let top = all.map(at).max(), top >= floor else { return [] }
        var seen = Set<String>()
        return all.filter { at($0) < floor && seen.insert($0.id).inserted }.sorted { at($0) > at($1) }
    }

    /// how many logs a feed lays out at a time
    public static let page = 40
    /// rows for a long feed, forty logs at a time, so an old log further down never moves a
    /// title that's already on the page
    public static func pages(_ es: [Entry], count: Int) -> [FeedRow] {
        var out: [FeedRow] = []
        for p in 0..<max(1, count) {
            let part = Array(es.dropFirst(p * page).prefix(page))
            guard !part.isEmpty else { break }
            out += rows(part).map { row in
                guard case .group(var g) = row else { return row }
                g.page = p
                return .group(g)
            }
        }
        return out
    }

    /// episodes count toward their season
    public static func groupKey(_ id: String) -> String { PartID(id).map { $0.isEpisode ? $0.seasonId : id } ?? id }

    /// a log with nothing said about it is a fact, not a conversation
    public static func plain(_ e: Entry) -> Bool {
        (e.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (e.loved ?? []).isEmpty
    }

    public static func rows(_ es: [Entry], maxLine: Int = 4) -> [FeedRow] {
        // titles two or more people logged
        var byKey: [String: [Entry]] = [:], logs: [String: [Entry]] = [:]
        for e in es {
            let k = groupKey(e.workId)
            logs[k, default: []].append(e)
            if let i = (byKey[k] ?? []).firstIndex(where: { $0.userId == e.userId }) {
                // a score for the season itself says more than their newest episode
                if e.workId == k, byKey[k]![i].workId != k { byKey[k]![i] = e }
            } else { byKey[k, default: []].append(e) }
        }
        var rows: [FeedRow] = [], drawn = Set<String>()
        for e in es {
            let k = groupKey(e.workId)
            if let g = byKey[k], g.count >= 2 {
                if drawn.insert(k).inserted { rows.append(.group(FeedGroup(key: k, entries: g, logs: logs[k]))) }
                continue
            }
            if plain(e), case .line(let run)? = rows.last, run[0].userId == e.userId, run.count < maxLine {
                rows[rows.count - 1] = .line(run + [e])
            } else {
                rows.append(plain(e) ? .line([e]) : .card(e))
            }
        }
        return rows
    }

    /// a note with its spoilers said as "[spoiler]" (noteText)
    public static func noteText(_ s: String?) -> String {
        guard let s else { return "" }
        return s.replacingOccurrences(of: #"\|\|[\s\S]*?\|\|"#, with: "[spoiler]", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "rue and ali", "a, b and c", "a, b and 3 more"
    public static func list(_ who: [String], max: Int = 3) -> String {
        switch who.count {
        case 0: return ""
        case 1: return who[0]
        case 2: return who.joined(separator: " and ")
        case ...max: return who.dropLast().joined(separator: ", ") + " and " + who.last!
        default: return who.prefix(2).joined(separator: ", ") + " and \(who.count - 2) more"
        }
    }

    /// "you and rue liked this", "mo and 2 others reacted to this" (likeLine)
    public static func likeLine(_ e: Entry, me: String, name: (String) -> String?) -> String? {
        let rs = e.reactions ?? []
        guard !rs.isEmpty else { return nil }
        var names: [String] = []
        if rs.contains(where: { $0.userId == me }) { names.append("you") }
        for r in rs where r.userId != me && names.count < 2 {
            if let n = name(r.userId), !names.contains(n) { names.append(n) }
        }
        let rest = rs.count - names.count
        let kinds = Set(rs.map(ReactionKind.kind))
        let verb = kinds.count > 1 ? "reacted to this" : "\(ReactionKind.verb(kinds.first!)) this"
        if names.isEmpty { return "\(rest) \(rest == 1 ? "person" : "people") \(verb)" }
        if rest == 0 { return "\(list(names, max: 2)) \(verb)" }
        return "\(names.joined(separator: ", ")) and \(rest) other\(rest == 1 ? "" : "s") \(verb)"
    }

    /// "Earlier today you gave it 3★. You now say 4★." (the correction under a changed score):
    /// the day's name within the week, the date after that
    public static func correction(_ e: Entry, mine: Bool, today: String) -> String? {
        guard let was = e.context?["was"]?.int, was != e.score else { return nil }
        var when = "Earlier"
        if let day = e.context?["fixed"]?.string {
            if day == today { when = "Earlier today" }
            else if let d = Stamp.date(day), let t = Stamp.date(today) {
                let week = t.timeIntervalSince(d) < 6.5 * 86400
                when = "Until " + d.formatted(week ? .dateTime.weekday(.wide) : .dateTime.day().month(.abbreviated))
            }
        }
        let who = mine ? "you" : e.profile?.handle ?? "they"
        return "\(when) \(who) gave it \(Score.label(was)). \(mine ? "You now say" : (e.profile?.handle ?? "They") + " now says") \(Score.label(e.score))."
    }
}

// MARK: what's new since you last looked (the Feed tab's dot and the "New" line)

extension FeedRow {
    /// everyone's logs in the row
    public var entries: [Entry] {
        switch self {
        case .group(let g): g.logs
        case .line(let es): es
        case .card(let e): [e]
        }
    }
}

extension Feed {
    /// a stamp as Supabase or we wrote it, with or without fractions of a second
    public static func when(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// has one of your people logged something after `mark`? (your own logs don't count)
    public static func fresh(_ es: [Entry], me: String, since mark: Date) -> Bool {
        es.contains { $0.userId != me && (when($0.createdAt) ?? .distantPast) > mark }
    }

    /// where the "New" line goes: above the first row with nothing in it after `mark`, and only
    /// when there are new rows above it and seen ones below (all new or all seen: no line)
    public static func newLine(_ rows: [FeedRow], me: String, since mark: Date) -> Int? {
        guard let i = rows.firstIndex(where: { !fresh($0.entries, me: me, since: mark) }), i > 0 else { return nil }
        return i
    }
}
