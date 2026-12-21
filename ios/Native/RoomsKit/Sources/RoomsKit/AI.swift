import Foundation

// Your AI: a key you give an assistant (Grok, Claude, anything that makes web requests),
// which reads your own log through ai_read and sends picks through ai_send. A pick waits
// until you take it or let it go (schema v61).

/// a key you made; the key itself is shown once and never kept
public struct AIKey: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var label: String
    public var canRead: Bool
    public var createdAt: String?
    public var lastUsedAt: String?
    public init(id: String, label: String, canRead: Bool = true, createdAt: String? = nil, lastUsedAt: String? = nil) {
        self.id = id; self.label = label; self.canRead = canRead; self.createdAt = createdAt; self.lastUsedAt = lastUsedAt
    }
    enum CodingKeys: String, CodingKey {
        case id, label
        case canRead = "can_read", createdAt = "created_at", lastUsedAt = "last_used_at"
    }
}

/// something your AI sent: put it on Up next, log it, or put it on a run
public struct AIPick: Codable, Hashable, Identifiable, Sendable {
    public enum Action: String, Codable, Sendable { case upNext = "up_next", log, run }

    public var id: String
    public var action: Action
    public var kind: Kind?
    public var title: String
    public var year: String?
    /// one of yours it read, when it named it ("film:603")
    public var workId: String?
    /// a log's half stars, 1 to 10
    public var score: Int?
    public var day: String?
    public var note: String?
    public var reason: String?
    /// a run's title, for a run pick
    public var run: String?
    /// the key's name when it was sent: "Grok"
    public var from: String?
    public var status: String = "waiting"
    public var createdAt: String?

    public init(id: String, action: Action, kind: Kind? = nil, title: String, year: String? = nil, workId: String? = nil,
                score: Int? = nil, day: String? = nil, note: String? = nil, reason: String? = nil, run: String? = nil,
                from: String? = nil, createdAt: String? = nil) {
        self.id = id; self.action = action; self.kind = kind; self.title = title; self.year = year; self.workId = workId
        self.score = score; self.day = day; self.note = note; self.reason = reason; self.run = run; self.from = from
        self.createdAt = createdAt
    }
    enum CodingKeys: String, CodingKey {
        case id, action, kind, title, year, score, day, note, reason, run, status
        case workId = "work_id", from = "from_label", createdAt = "created_at"
    }

    /// who sent it, for "Grok suggests"
    public var sender: String { (from?.isEmpty == false ? from : nil) ?? "Your AI" }

    /// the line under the title on Home
    public var line: String {
        switch action {
        case .upNext: return reason ?? "For your Up next"
        case .log:
            let when = day.map { " · \(AI.when($0))" } ?? ""
            return (note.map { "\u{201C}\($0)\u{201D}" } ?? "You told \(sender)") + when
        case .run: return "For \(run ?? "a run")" + (reason.map { " · \($0)" } ?? "")
        }
    }

    /// the question asked of the catalog, as the importer asks it
    public var asImport: ImportItem { ImportItem(title: title, year: year ?? "", kind: kind) }
}

public enum AI {
    /// "today", "yesterday", "Sat 20 Dec"
    public static func when(_ day: String, today: String = Stamp.today()) -> String {
        guard let d = Stamp.date(day) else { return day }
        if day == today { return "today" }
        if let t = Stamp.date(today), Calendar(identifier: .gregorian).dateComponents([.day], from: d, to: t).day == 1 { return "yesterday" }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_AU"); f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }

    /// what's pasted into the assistant with the key: how to read the log and send picks
    public static func briefing(key: String, canRead: Bool, url: URL = SupabaseService.url, anonKey: String = SupabaseService.anonKey) -> String {
        let base = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/rest/v1/rpc"
        var s = """
        You can see my Print Run log and send me picks. Print Run is where I log the films, shows, books and games I finish. \
        Nothing you send changes anything by itself: each pick waits in the app until I take it or let it go.

        My key: \(key)
        Every call is a POST with these headers:
        apikey: \(anonKey)
        Content-Type: application/json

        """
        if canRead {
            s += """

            READ MY LOG
            POST \(base)/ai_read
            Body: {"p_token":"<my key>"}
            It gives back my logs (stars out of 5, in halves, with the day and any note), my Up next, what I'm partway through \
            (on_the_go), my runs (lists I keep), and the picks you've sent with what I did with them. Read it before you suggest \
            anything, so you don't suggest what I've already logged or already have on Up next.

            """
        }
        s += """

        SEND A PICK
        POST \(base)/ai_send
        Body: {"p_token":"<my key>","p_pick":{...}}
        One of these in p_pick:
        - Put something on my Up next: {"action":"up_next","title":"Past Lives","kind":"film","year":"2023","reason":"one short line on why"}
        - Log something I've told you I finished: {"action":"log","title":"Heat","kind":"film","year":"1995","stars":4,"day":"2026-12-20","note":"what I said about it"}
        - Add to one of my runs: {"action":"run","title":"Thief","kind":"film","year":"1981","run":"Heist films"}
        kind is film, tv, book or game. stars go from 0.5 to 5 in halves; if I give a score out of 10, halve it. day is yyyy-mm-dd \
        (leave it out for today). Give the year whenever you know it, so the right one is found. Keep reasons to one plain line, \
        and only use my words in a note.

        RULES
        - Only send what I ask for, or picks I've said I want. Don't send the same thing twice.
        - Never make up a log: only log what I've told you I finished, with the stars I gave.
        - If you can't make web requests, write the pick out and I'll add it myself.
        """
        return s
    }
}
