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
                            workId: e.workId, entryId: e.id, score: e.score))
        }
        // waiting for an answer, however old: it stays till you say yes or no
        for h in s.handedToMe {
            out.append(Note(kind: .handover, id: "h" + h.id, at: h.createdAt ?? "", personId: h.sender,
                            workId: h.workId, handoverId: h.id, note: h.note))
        }
        return out.sorted { $0.at > $1.at }
    }

    /// the ones since you last opened the bell
    public static func fresh(_ ns: [Note], since mark: String) -> [Note] { ns.filter { $0.at > mark } }

    /// the words after the name (noteRow)
    public static func line(_ n: Note, title: String?) -> String {
        switch n.kind {
        case .follow: return "started following you"
        case .react:
            let verb = ReactionKind.verb(n.react ?? "like")
            return title.map { "\(verb) what you said about \($0)" } ?? "\(verb) something you wrote"
        case .reply: return title.map { "replied to you about \($0)" } ?? "replied to you"
        case .upNext:
            return "finished \(title ?? "something"), which is on your Up next" + (n.score.map { " · " + Score.label($0) } ?? "")
        case .handover:
            return "says \(Kind(rawValue: String((n.workId ?? "").prefix { $0 != ":" }))?.verbTo ?? "watch") \(title ?? "this")"
        }
    }
}
