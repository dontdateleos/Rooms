import Foundation

// What the app writes, shaped the way the tables take it.

/// a works row (ensureWork / ensurePart in index.html)
struct WorkRow: Encodable {
    var id: String
    var kind: String
    var title: String
    var year: String
    var cover: String
    var creator: String
    var length: Int
    var meta: JSONValue?
    var credits: JSONValue?
    var release: String?
    var parent_id: String?

    init(_ w: Work) {
        id = w.id; kind = w.kind.rawValue; title = w.title; year = w.year ?? ""; cover = w.cover ?? ""
        creator = w.creator ?? ""; length = w.length ?? 0; meta = w.meta; credits = w.credits; release = w.release
        parent_id = PartID(w.id)?.parentId
    }

    func encode(to encoder: Encoder) throws {
        enum K: String, CodingKey { case id, kind, title, year, cover, creator, length, meta, credits, release, parent_id }
        var c = encoder.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(kind, forKey: .kind); try c.encode(title, forKey: .title)
        try c.encode(year, forKey: .year); try c.encode(cover, forKey: .cover); try c.encode(creator, forKey: .creator)
        try c.encode(length, forKey: .length)
        // parts carry no credits, and a show saved again shouldn't lose what it had
        try c.encodeIfPresent(meta, forKey: .meta); try c.encodeIfPresent(credits, forKey: .credits)
        try c.encodeIfPresent(release, forKey: .release)
        if PartID.isPart(id) { try c.encode(parent_id, forKey: .parent_id) }
    }
}

/// an entries row, as the log sheet saves it
struct EntryRow: Encodable {
    var draft: EntryDraft
    var userId: String
    /// only on the way in
    var id: String? = nil

    func encode(to encoder: Encoder) throws {
        enum K: String, CodingKey { case id, user_id, work_id, rated_on, score, note, loved, context, breakdown, room_only, `private` }
        var c = encoder.container(keyedBy: K.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encode(userId, forKey: .user_id); try c.encode(draft.workId, forKey: .work_id)
        try c.encode(draft.ratedOn, forKey: .rated_on); try c.encode(draft.score, forKey: .score)
        // nulls are sent, so an edit that clears a note clears it
        let note = draft.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        try c.encode(note?.isEmpty == false ? note : nil, forKey: .note)
        try c.encode(draft.loved?.isEmpty == false ? draft.loved : nil, forKey: .loved)
        try c.encode(draft.context?.isEmpty == false ? draft.context : nil, forKey: .context)
        try c.encodeNil(forKey: .breakdown)
        try c.encode(draft.roomOnly, forKey: .room_only)
        try c.encodeIfPresent(draft.isPrivate, forKey: .private)
    }
}

struct NowRow: Encodable {
    var user_id: String
    var work_id: String
    var at: String?
    var updated_at: String
    var started_on: String?
    func encode(to encoder: Encoder) throws {
        enum K: String, CodingKey { case user_id, work_id, at, updated_at, started_on }
        var c = encoder.container(keyedBy: K.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(work_id, forKey: .work_id)
        try c.encode(at, forKey: .at); try c.encode(updated_at, forKey: .updated_at)
        // only on the way in: saying where you're up to mustn't restart the clock
        try c.encodeIfPresent(started_on, forKey: .started_on)
    }
}

extension Stamp {
    /// now, the way Postgres takes it
    public static func now(_ d: Date = Date()) -> String {
        iso(d)
    }
    /// today on your own calendar (today() in index.html), not UTC's
    public static func today(_ d: Date = Date()) -> String {
        let c = Calendar.current.timeZone
        var g = Calendar(identifier: .gregorian); g.timeZone = c
        let p = g.dateComponents([.year, .month, .day], from: d)
        func two(_ n: Int?) -> String { let n = n ?? 1; return n < 10 ? "0\(n)" : "\(n)" }
        return "\(p.year ?? 2000)-\(two(p.month))-\(two(p.day))"
    }
}
