import Foundation

// The pillar tables (schema.sql), as the app reads them. Ids stay strings: uuids from
// Supabase, short made-up ones in the demo. Timestamps stay as the text Postgres sends
// (see `Stamp`), so a format we didn't expect can never fail a whole decode.

public enum Kind: String, Codable, CaseIterable, Sendable {
    case film, tv, book, game

    public var label: String {
        switch self { case .film: "Film"; case .tv: "TV"; case .book: "Book"; case .game: "Game" }
    }
    public var plural: String {
        switch self { case .film: "Films"; case .tv: "Shows"; case .book: "Books"; case .game: "Games" }
    }
    /// what you did with one: "Watched", "Read", "Played"
    public var verb: String {
        switch self { case .film, .tv: "Watched"; case .book: "Read"; case .game: "Played" }
    }
}

/// profiles.avatar: the character somebody picked. Only the new look's fields matter here.
public struct Avatar: Codable, Hashable, Sendable {
    public var blob: String?
    public var tbg: Int?
    /// false once you've picked it yourself
    public var auto: Bool?
    public init(blob: String? = nil, tbg: Int? = nil, auto: Bool? = nil) { self.blob = blob; self.tbg = tbg; self.auto = auto }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blob = try? c.decodeIfPresent(String.self, forKey: .blob)
        // tbg has been written as a number; anything else means "not picked"
        tbg = (try? c.decodeIfPresent(Int.self, forKey: .tbg)) ?? nil
        auto = (try? c.decodeIfPresent(Bool.self, forKey: .auto)) ?? nil
    }
}

public struct Profile: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var handle: String
    public var bio: String?
    public var avatar: Avatar?
    public var goals: JSONValue?
    public var covers: JSONValue?
    public var backdrop: String?
    public var publicPage: Bool?
    public var founder: Bool?
    public var createdAt: String?

    public init(id: String, handle: String, bio: String? = nil, avatar: Avatar? = nil) {
        self.id = id; self.handle = handle; self.bio = bio; self.avatar = avatar
    }

    enum CodingKeys: String, CodingKey {
        case id, handle, bio, avatar, goals, covers, backdrop, founder
        case publicPage = "public_page", createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        handle = try c.decode(String.self, forKey: .handle)
        bio = try c.decodeIfPresent(String.self, forKey: .bio)
        avatar = try? c.decodeIfPresent(Avatar.self, forKey: .avatar)
        goals = try c.decodeIfPresent(JSONValue.self, forKey: .goals)
        covers = try c.decodeIfPresent(JSONValue.self, forKey: .covers)
        backdrop = try c.decodeIfPresent(String.self, forKey: .backdrop)
        publicPage = try c.decodeIfPresent(Bool.self, forKey: .publicPage)
        founder = try c.decodeIfPresent(Bool.self, forKey: .founder)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
    }
}

public struct Work: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: Kind
    public var title: String
    public var year: String?
    public var cover: String?
    public var creator: String?
    public var length: Int?
    public var meta: JSONValue?
    public var credits: JSONValue?
    public var release: String?
    public var parentId: String?
    /// the demo's two poster colours, for the drawn cover when there's no picture
    public var demoColours: [String]?

    public init(id: String, kind: Kind, title: String, year: String? = nil, cover: String? = nil, creator: String? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.year = year; self.cover = cover; self.creator = creator
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, year, cover, creator, length, meta, credits, release
        case parentId = "parent_id", demoColours = "demo_colours"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decode(Kind.self, forKey: .kind)) ?? Kind(rawValue: String(id.prefix { $0 != ":" })) ?? .film
        title = try c.decode(String.self, forKey: .title)
        year = (try? c.decodeIfPresent(String.self, forKey: .year)) ?? (try? c.decodeIfPresent(Int.self, forKey: .year)).flatMap { $0.map(String.init) }
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
        creator = try c.decodeIfPresent(String.self, forKey: .creator)
        length = try? c.decodeIfPresent(Int.self, forKey: .length)
        meta = try c.decodeIfPresent(JSONValue.self, forKey: .meta)
        credits = try c.decodeIfPresent(JSONValue.self, forKey: .credits)
        release = try c.decodeIfPresent(String.self, forKey: .release)
        parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
        demoColours = try c.decodeIfPresent([String].self, forKey: .demoColours)
    }

    /// a season or an episode (ids like tv:1:s1 and tv:1:s1e2)
    public var isPart: Bool { parentId != nil }
    public var genres: [String] { meta?["genres"]?.strings ?? [] }
    public var overview: String? { meta?["overview"]?.string }
    public var backdrop: String? { meta?["backdrop"]?.string.flatMap { $0.isEmpty ? nil : $0 } }

    /// the cover as a full URL: works store either one or a TMDB path (see coverSrc in index.html)
    public var coverURL: URL? { Work.imageURL(cover, size: "w342") }
    /// only TMDB's or IGDB's, as backdropOf in index.html allows
    public var backdropURL: URL? {
        guard let u = Work.imageURL(backdrop, size: "w780"), let h = u.host, u.scheme == "https",
              h == "image.tmdb.org" || h == "images.igdb.com" else { return nil }
        return u
    }

    public static let imageHosts: Set<String> = ["image.tmdb.org", "images.igdb.com", "covers.openlibrary.org"]

    public static func imageURL(_ s: String?, size: String) -> URL? {
        guard let s, !s.isEmpty, !s.hasPrefix("data:") else { return nil }
        // a full address only from the three places covers come from, so a title someone
        // added can't make every phone that shows it call a server of their choosing
        if s.hasPrefix("http") {
            guard let u = URL(string: s), u.scheme == "https", let h = u.host, imageHosts.contains(h) else { return nil }
            return u
        }
        if s.hasPrefix("/") { return URL(string: "https://image.tmdb.org/t/p/\(size)\(s)") }
        return nil
    }
}

public struct Reaction: Codable, Hashable, Sendable {
    public var entryId: String
    public var userId: String
    public var kind: String?
    public var createdAt: String?
    public init(entryId: String, userId: String, kind: String? = nil, createdAt: String? = nil) {
        self.entryId = entryId; self.userId = userId; self.kind = kind; self.createdAt = createdAt
    }
    enum CodingKeys: String, CodingKey { case entryId = "entry_id", userId = "user_id", kind, createdAt = "created_at" }
}

public struct Reply: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var entryId: String?
    public var userId: String
    public var body: String
    public var createdAt: String?
    public var profile: Profile?
    public init(id: String, entryId: String?, userId: String, body: String, createdAt: String? = nil, profile: Profile? = nil) {
        self.id = id; self.entryId = entryId; self.userId = userId; self.body = body; self.createdAt = createdAt; self.profile = profile
    }
    enum CodingKeys: String, CodingKey { case id, entryId = "entry_id", userId = "user_id", body, createdAt = "created_at", profile = "profiles" }
}

public struct Entry: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var userId: String
    public var workId: String
    /// yyyy-MM-dd
    public var ratedOn: String
    /// half stars, 1...10 (10 is five stars)
    public var score: Int
    public var note: String?
    public var loved: [String]?
    public var breakdown: JSONValue?
    public var context: JSONValue?
    public var `private`: Bool?
    public var roomOnly: Bool?
    public var part: Bool?
    public var createdAt: String?
    // embedded by ENTRY_SEL
    public var profile: Profile?
    public var work: Work?
    public var reactions: [Reaction]?
    public var replies: [Reply]?

    enum CodingKeys: String, CodingKey {
        case id, score, note, loved, breakdown, context, `private`, part, reactions, replies
        case userId = "user_id", workId = "work_id", ratedOn = "rated_on", roomOnly = "room_only", createdAt = "created_at"
        case profile = "profiles", work = "works"
    }

    public init(id: String, userId: String, workId: String, ratedOn: String, score: Int, note: String? = nil) {
        self.id = id; self.userId = userId; self.workId = workId; self.ratedOn = ratedOn; self.score = score; self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        userId = try c.decode(String.self, forKey: .userId)
        workId = try c.decode(String.self, forKey: .workId)
        ratedOn = try c.decode(String.self, forKey: .ratedOn)
        score = try c.decode(Int.self, forKey: .score)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        breakdown = try c.decodeIfPresent(JSONValue.self, forKey: .breakdown)
        context = try c.decodeIfPresent(JSONValue.self, forKey: .context)
        `private` = try c.decodeIfPresent(Bool.self, forKey: .private)
        roomOnly = try c.decodeIfPresent(Bool.self, forKey: .roomOnly)
        part = try c.decodeIfPresent(Bool.self, forKey: .part)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile)
        work = try c.decodeIfPresent(Work.self, forKey: .work)
        reactions = try c.decodeIfPresent([Reaction].self, forKey: .reactions)
        replies = try c.decodeIfPresent([Reply].self, forKey: .replies)
        // older logs used words the bubbles have since been renamed from ("the look" is now
        // "how it looked"): read them as today's, so one thing isn't counted twice
        let kind = Kind(id: workId)
        if let l = try c.decodeIfPresent([String].self, forKey: .loved) {
            var seen = Set<String>()
            loved = l.map { LoveWord.now($0, kind: kind) }.filter { seen.insert($0).inserted }
        }
    }

    /// what somebody kept from it, and where they stopped if they didn't finish
    public var line: String? { context?["line"]?.string }
    public var stoppedAt: String? { context?["stopped"]?.string }
    public var didNotFinish: String? { context?["done"]?.string }
}

/// the bubbles' old names, as today's (LOVE_OLD and loveWord in index.html)
public enum LoveWord {
    static let old: [String: String] = [
        "the directing": "how it looked", "the sets": "how it looked", "the look": "how it looked", "the art": "how it looked",
        "the editing": "kept me hooked", "the atmosphere": "the vibe", "the dialogue": "great lines", "the season": "the story",
        "the cast": "the acting", "the structure": "the story", "the voice": "the writing", "the controls": "how it plays", "the sound": "the music",
    ]
    public static func now(_ k: String, kind: Kind?) -> String {
        if k == "the pacing" { return kind == .book ? "couldn't put it down" : kind == .game ? "couldn't stop playing" : "kept me hooked" }
        if k == "the writing" && (kind == .film || kind == .tv) { return "the story" }
        return old[k] ?? k
    }
}

/// nows: what somebody is partway through
public struct Now: Codable, Hashable, Sendable {
    public var userId: String
    public var workId: String
    public var startedOn: String?
    /// "S2 E4", "p. 310 of 496", "40%"
    public var at: String?
    public var updatedAt: String?
    public var work: Work?
    public init(userId: String, workId: String, startedOn: String? = nil, at: String? = nil, updatedAt: String? = nil, work: Work? = nil) {
        self.userId = userId; self.workId = workId; self.startedOn = startedOn; self.at = at; self.updatedAt = updatedAt; self.work = work
    }
    enum CodingKeys: String, CodingKey { case userId = "user_id", workId = "work_id", startedOn = "started_on", at, updatedAt = "updated_at", work = "works" }
}

/// lists: Up next is your list
public struct UserList: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var owner: String
    public var name: String
    public var createdAt: String?
    enum CodingKeys: String, CodingKey { case id, owner, name, createdAt = "created_at" }
}

public struct ListItem: Codable, Hashable, Sendable {
    public var listId: String
    public var workId: String
    public var addedAt: String?
    public var position: Int?
    public var work: Work?
    public init(listId: String, workId: String, addedAt: String? = nil, position: Int? = nil, work: Work? = nil) {
        self.listId = listId; self.workId = workId; self.addedAt = addedAt; self.position = position; self.work = work
    }
    enum CodingKeys: String, CodingKey { case listId = "list_id", workId = "work_id", addedAt = "added_at", position, work = "works" }
}

/// theme_lists: the Lists tab
public struct ThemeList: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var owner: String
    public var title: String
    public var note: String?
    public var ranked: Bool
    public var open: Bool
    public var due: String?
    public var createdAt: String?
    public var updatedAt: String?
    enum CodingKeys: String, CodingKey { case id, owner, title, note, ranked, open, due, createdAt = "created_at", updatedAt = "updated_at" }

    public init(id: String, owner: String, title: String, note: String? = nil, ranked: Bool = false, open: Bool = false,
                due: String? = nil, createdAt: String? = nil, updatedAt: String? = nil) {
        self.id = id; self.owner = owner; self.title = title; self.note = note; self.ranked = ranked; self.open = open
        self.due = due; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        owner = try c.decode(String.self, forKey: .owner)
        title = try c.decode(String.self, forKey: .title)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        ranked = try c.decodeIfPresent(Bool.self, forKey: .ranked) ?? false
        open = try c.decodeIfPresent(Bool.self, forKey: .open) ?? false
        due = try c.decodeIfPresent(String.self, forKey: .due)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }
}

public struct ThemeListItem: Codable, Hashable, Sendable {
    public var listId: String
    public var workId: String
    public var addedBy: String?
    public var position: Int?
    public var addedAt: String?
    enum CodingKeys: String, CodingKey { case listId = "list_id", workId = "work_id", addedBy = "added_by", position, addedAt = "added_at" }
    public init(listId: String, workId: String, addedBy: String? = nil, position: Int? = nil, addedAt: String? = nil) {
        self.listId = listId; self.workId = workId; self.addedBy = addedBy; self.position = position; self.addedAt = addedAt
    }
}

public struct ThemeListLike: Codable, Hashable, Sendable {
    public var listId: String
    public var userId: String
    public init(listId: String, userId: String) { self.listId = listId; self.userId = userId }
    enum CodingKeys: String, CodingKey { case listId = "list_id", userId = "user_id" }
}

public struct Follow: Codable, Hashable, Sendable {
    public var follower: String
    public var followee: String
    public var createdAt: String?
    public init(follower: String, followee: String, createdAt: String? = nil) { self.follower = follower; self.followee = followee; self.createdAt = createdAt }
    enum CodingKeys: String, CodingKey { case follower, followee, createdAt = "created_at" }
}

/// handovers: "watch this", from one of your people to you (or you to them). It waits in the
/// bell until it's answered; yes puts it on Up next, no just clears it and is never told.
public struct Handover: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sender: String
    public var recipient: String
    public var workId: String
    public var note: String?
    public var createdAt: String?
    public var actedAt: String?
    public var accepted: Bool?
    public var work: Work?
    public init(id: String, sender: String, recipient: String, workId: String, note: String? = nil, createdAt: String? = nil,
                actedAt: String? = nil, accepted: Bool? = nil, work: Work? = nil) {
        self.id = id; self.sender = sender; self.recipient = recipient; self.workId = workId; self.note = note
        self.createdAt = createdAt; self.actedAt = actedAt; self.accepted = accepted; self.work = work
    }
    enum CodingKeys: String, CodingKey {
        case id, sender, recipient, note, accepted, work = "works"
        case workId = "work_id", createdAt = "created_at", actedAt = "acted_at"
    }
}

public struct Room: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var code: String?
    public var colour: String?
    /// whoever opened it: they can change its code
    public var createdBy: String?
    /// its cut-out symbol (Symbols.rooms); nil until someone picks one
    public var symbol: String?
    public init(id: String, name: String, code: String? = nil, colour: String? = nil, createdBy: String? = nil, symbol: String? = nil) {
        self.id = id; self.name = name; self.code = code; self.colour = colour; self.createdBy = createdBy; self.symbol = symbol
    }
    enum CodingKeys: String, CodingKey { case id, name, code, colour, createdBy = "created_by", symbol }
}

public struct RoomMember: Codable, Hashable, Sendable {
    public var roomId: String
    public var userId: String
    public var joinedAt: String?
    public init(roomId: String, userId: String, joinedAt: String? = nil) { self.roomId = roomId; self.userId = userId; self.joinedAt = joinedAt }
    enum CodingKeys: String, CodingKey { case roomId = "room_id", userId = "user_id", joinedAt = "joined_at" }
}

/// seen: episodes ticked off without a score
public struct Seen: Codable, Hashable, Sendable {
    public var userId: String
    public var workId: String
    public var seenOn: String?
    enum CodingKeys: String, CodingKey { case userId = "user_id", workId = "work_id", seenOn = "seen_on" }
}

/// top_lists: "all time" and the Ranked orders ("rank:film" and so on)
public struct TopList: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var owner: String
    public var name: String
    public init(id: String, owner: String, name: String) { self.id = id; self.owner = owner; self.name = name }
}

public struct TopListItem: Codable, Hashable, Sendable {
    public var topListId: String
    public var workId: String
    public var rank: Int
    enum CodingKeys: String, CodingKey { case topListId = "top_list_id", workId = "work_id", rank }
    public init(topListId: String, workId: String, rank: Int) { self.topListId = topListId; self.workId = workId; self.rank = rank }
}

/// Postgres timestamps and dates, read when they're needed.
public enum Stamp {
    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let isoPlain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static let day: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; return f
    }()

    /// "2026-12-17T03:06:53.223Z", "2026-12-17T03:06:53+00:00", "2026-12-17 03:06:53.12345+00" or "2026-12-17"
    public static func date(_ s: String?) -> Date? {
        guard var s, !s.isEmpty else { return nil }
        if s.count == 10 { return day.date(from: s) }
        s = s.replacingOccurrences(of: " ", with: "T")
        if s.hasSuffix("+00") { s += ":00" }
        // Postgres can send six decimal places; ISO8601DateFormatter wants three at most
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { !$0.isNumber && $0 != "." }) {
            let frac = s[s.index(after: dot)..<end]
            if frac.count > 3 { s.replaceSubrange(s.index(after: dot)..<end, with: frac.prefix(3)) }
        }
        return iso.date(from: s) ?? isoPlain.date(from: s)
    }

    public static func dayString(_ d: Date) -> String { day.string(from: d) }
    /// a moment as the database writes it
    public static func iso(_ d: Date) -> String { iso.string(from: d) }
}
