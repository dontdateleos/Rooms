import Foundation

/// The bell, "What happened" (noteList in index.html): somebody started following you,
/// answered something you wrote with a face, or finished a thing on your Up next. One list,
/// newest first. The room games aren't ported.
public struct Note: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case follow, react, reply, upNext, handover }
    public var kind: Kind
    public var id: String
    public var at: String
    public var personId: String
    /// what it's about: your entry's title for a face, the finished thing for Up next
    public var workId: String?
    public var entryId: String?
    /// the face they answered with
    public var react: String?
    /// their score on the thing they finished
    public var score: Int?
    /// the handover to answer, and the line that came with it (or what they replied)
    public var handoverId: String?
    public var note: String?
    /// the other things on your Up next they finished within a day of it (`Notes.together`)
    public var others: [String] = []
}

public enum Notes {
    /// everything from the last month, newest first
    public static func list(_ s: Snapshot, now: Date = Date(), days: Double = 30) -> [Note] {
        let cut = now.addingTimeInterval(-days * 86400)
        let recent: (String?) -> Bool = { at in (Stamp.date(at) ?? .distantPast) >= cut }
        var out: [Note] = []
        for f in s.followers where f.follower != s.me.id && recent(f.createdAt) {
            out.append(Note(kind: .follow, id: "f" + f.follower, at: f.createdAt ?? "", personId: f.follower))
        }
        for e in s.mine + s.myParts {
            for r in e.replies ?? [] where r.userId != s.me.id && recent(r.createdAt) {
                out.append(Note(kind: .reply, id: "r" + r.id, at: r.createdAt ?? "", personId: r.userId,
                                workId: e.workId, entryId: e.id, note: Feed.noteText(r.body)))
            }
            for r in e.reactions ?? [] where r.userId != s.me.id && recent(r.createdAt) {
                out.append(Note(kind: .react, id: "l" + e.id + r.userId, at: r.createdAt ?? "", personId: r.userId,
                                workId: e.workId, entryId: e.id, react: ReactionKind.kind(r)))
            }
        }
        let waiting = Set(s.upNext.map(\.workId))
        for e in s.feed where waiting.contains(e.workId) && !s.logged(e.workId) && recent(e.createdAt) {
            out.append(Note(kind: .upNext, id: "u" + e.id, at: e.createdAt ?? "", personId: e.userId,
                            workId: e.workId, entryId: e.id, score: Ahead.held(e, s) == nil ? e.score : nil))
        }
        // waiting for an answer, however old: it stays till you say yes or no
        for h in s.handedToMe {
            out.append(Note(kind: .handover, id: "h" + h.id, at: h.createdAt ?? "", personId: h.sender,
                            workId: h.workId, handoverId: h.id, note: h.note))
        }
        return out.sorted { $0.at > $1.at }
    }

    /// what one person finished off your Up next within a day of itself shares a row, the newest leading
    public static func together(_ ns: [Note]) -> [Note] {
        var out: [Note] = []
        for n in ns {
            if n.kind == .upNext, let w = n.workId, let at = Stamp.date(n.at),
               let i = out.firstIndex(where: { o in
                   o.kind == .upNext && o.personId == n.personId && o.workId != w && !o.others.contains(w)
                       && Stamp.date(o.at).map { abs($0.timeIntervalSince(at)) <= 86400 } == true
               }) {
                out[i].others.append(w)
            } else { out.append(n) }
        }
        return out
    }

    /// the ones since you last opened the bell
    public static func fresh(_ ns: [Note], since mark: String) -> [Note] { ns.filter { $0.at > mark } }

    /// the words after the name (noteRow)
    public static func line(_ n: Note, title: String?, other: String? = nil) -> String {
        switch n.kind {
        case .follow: return "started following you"
        case .react:
            let verb = ReactionKind.verb(n.react ?? "like")
            return title.map { "\(verb) what you said about \($0)" } ?? "\(verb) something you wrote"
        case .reply: return title.map { "replied to you about \($0)" } ?? "replied to you"
        case .upNext where n.others.count == 1:
            return "finished \(title ?? "something") and \(other ?? "something else"), both on your Up next"
        case .upNext where n.others.count > 1:
            return "finished \(title ?? "something") and \(n.others.count) others on your Up next"
        case .upNext:
            return "finished \(title ?? "something"), which is on your Up next" + (n.score.map { " · " + Score.label($0) } ?? "")
        case .handover:
            return "says \(Kind(rawValue: String((n.workId ?? "").prefix { $0 != ":" }))?.verbTo ?? "watch") \(title ?? "this")"
        }
    }
}
