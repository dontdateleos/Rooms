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
        case .group(let g): "g:" + g.key
        case .line(let es): "l:" + (es.first?.id ?? "")
        case .card(let e): "c:" + e.id
        }
    }
}

/// everyone on one title (episodes count toward their season)
public struct FeedGroup: Sendable {
    /// the work id, or the season's for episodes
    public var key: String
    /// newest first, one per person
    public var entries: [Entry]

    /// the title page this opens
    public var workId: String { PartID.isPart(key) ? PartID.showOf(key) : key }

    /// "rue and ali", "mo, cass and rue", "mo, cass and 3 more"
    public func names(me: String) -> String {
        let who = entries.map { $0.userId == me ? "you" : $0.profile?.handle ?? "someone" }
        return Feed.list(who, max: 3)
    }

    /// "both 4½★", "all 4★", "avg 4★"
    public var scoreLine: String? {
        let sc = entries.map(\.score).filter { $0 > 0 }
        guard !sc.isEmpty else { return nil }
        if sc.count == entries.count && sc.allSatisfy({ $0 == sc[0] }) {
            return "\(entries.count == 2 ? "both" : "all") \(Score.label(sc[0]))"
        }
        return "avg " + Score.label(Int((Double(sc.reduce(0, +)) / Double(sc.count)).rounded()))
    }

    /// the first thing anyone said about it
    public var said: Entry? { entries.first { !Feed.noteText($0.note).isEmpty } }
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

    /// what a feed shows: your people's (or a room's, yours included), newest first
    public static func entries(_ s: Snapshot, room: String? = nil, limit: Int = 40) -> [Entry] {
        let es: [Entry]
        if let room {
            let members = Set(s.roomMembers.filter { $0.roomId == room }.map(\.userId))
            let mine = s.mine.filter { $0.private != true }
            es = (s.feed + mine).filter { members.contains($0.userId) }
        } else {
            let ids = friendIds(s)
            es = s.feed.filter { ids.contains($0.userId) }
        }
        return Array(es.sorted { ($0.createdAt ?? $0.ratedOn) > ($1.createdAt ?? $1.ratedOn) }.prefix(limit))
    }

    /// episodes count toward their season
    public static func groupKey(_ id: String) -> String { PartID(id).map { $0.isEpisode ? $0.seasonId : id } ?? id }

    /// a log with nothing said about it is a fact, not a conversation
    public static func plain(_ e: Entry) -> Bool {
        (e.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (e.loved ?? []).isEmpty
    }

    public static func rows(_ es: [Entry], maxLine: Int = 4) -> [FeedRow] {
        // titles two or more people logged
        var byKey: [String: [Entry]] = [:]
        for e in es {
            let k = groupKey(e.workId)
            if !(byKey[k] ?? []).contains(where: { $0.userId == e.userId }) { byKey[k, default: []].append(e) }
        }
        var rows: [FeedRow] = [], drawn = Set<String>()
        for e in es {
            let k = groupKey(e.workId)
            if let g = byKey[k], g.count >= 2 {
                if drawn.insert(k).inserted { rows.append(.group(FeedGroup(key: k, entries: g))) }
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

    /// "Earlier today you gave it 3★. You now say 4★." (the correction under a changed score)
    public static func correction(_ e: Entry, mine: Bool, today: String) -> String? {
        guard let was = e.context?["was"]?.int, was != e.score else { return nil }
        let when = e.context?["fixed"]?.string.flatMap { $0 == today ? nil : Stamp.date($0) }
            .map { "On " + $0.formatted(.dateTime.weekday(.wide)) } ?? "Earlier today"
        let who = mine ? "you" : e.profile?.handle ?? "they"
        return "\(when) \(who) gave it \(Score.label(was)). \(mine ? "You now say" : (e.profile?.handle ?? "They") + " now says") \(Score.label(e.score))."
    }
}

// MARK: what's new since you last looked (the Feed tab's dot and the "New" line)

extension FeedRow {
    /// everyone's logs in the row
    public var entries: [Entry] {
        switch self {
        case .group(let g): g.entries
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
