import Foundation

/// The demo: seeded people, entries and lists (demo.json, written from demo.js by
/// tools/native-gen.mjs), held in memory, no network for data. It's what `-demo` runs and
/// how CI screenshots real screens. Every date in it moves with today, so "three days ago"
/// stays three days ago.
public final class DemoService: RoomsService, @unchecked Sendable {
    public let data: DemoData
    public var isDemo: Bool { true }

    public init(json: Data, today: Date = Date()) throws { data = try DemoData(json: json, today: today) }

    public func restore() async -> String? { data.me.id }
    public func signIn(email: String, password: String) async throws -> SignInResult { .signedIn(userId: data.me.id) }
    public func signUp(email: String, password: String) async throws -> SignInResult { .signedIn(userId: data.me.id) }
    public func sendCode(email: String) async throws {}
    public func verifyCode(email: String, code: String) async throws -> SignInResult { .signedIn(userId: data.me.id) }
    public func signOut() async {}
    public func profile(id: String) async throws -> Profile? { id == data.me.id ? data.me : data.profiles.first { $0.id == id } }
    public func claimHandle(userId: String, handle: String) async throws -> Profile {
        if let p = NameFilter.handleProblem(handle) { throw RoomsError.message(p) }
        var me = data.me; me.handle = handle; return me
    }
    public func snapshot(for me: Profile) async throws -> Snapshot { data.snapshot() }
}

public struct DemoData: Sendable {
    public var me: Profile
    public var profiles: [Profile]
    public var works: [Work]
    public var entries: [Entry]
    public var seen: [Seen]
    public var nows: [Now]
    public var lists: [UserList]
    public var listItems: [ListItem]
    public var rooms: [Room]
    public var roomMembers: [RoomMember]
    public var reactions: [Reaction]
    public var replies: [Reply]
    public var topLists: [TopList]
    public var topListItems: [TopListItem]
    public var themeLists: [ThemeList]
    public var themeListItems: [ThemeListItem]
    public var themeListLikes: [ThemeListLike]
    public var follows: [Follow]
    /// where things stream: work id → services
    public var providers: [String: [String]]

    struct File: Decodable {
        var generated_on: String
        var me: Profile
        var profiles: [Profile]
        var works: [Work]
        var entries: [Entry]
        var seen: [Seen]
        var nows: [Now]
        var lists: [UserList]
        var list_items: [ListItem]
        var rooms: [Room]
        var room_members: [RoomMember]
        var reactions: [Reaction]
        var replies: [Reply]
        var top_lists: [TopList]
        var top_list_items: [TopListItem]
        var theme_lists: [ThemeList]
        var theme_list_items: [ThemeListItem]
        var theme_list_likes: [ThemeListLike]
        var follows: [Follow]
        var providers: [String: [String]]?
    }

    public init(json: Data, today: Date = Date()) throws {
        // move every date by the days since the file was written
        let raw = try JSONDecoder().decode(JSONValue.self, from: json)
        let written = raw["generated_on"]?.string.flatMap { Stamp.date($0) } ?? today
        let cal = Calendar(identifier: .gregorian)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: written), to: cal.startOfDay(for: today)).day ?? 0
        let moved = days == 0 ? raw : DemoData.shift(raw, days: days)
        let f = try JSONDecoder().decode(File.self, from: try JSONEncoder().encode(moved))
        me = f.me; profiles = f.profiles; works = f.works; entries = f.entries; seen = f.seen; nows = f.nows
        lists = f.lists; listItems = f.list_items; rooms = f.rooms; roomMembers = f.room_members; reactions = f.reactions
        replies = f.replies; topLists = f.top_lists; topListItems = f.top_list_items; themeLists = f.theme_lists
        themeListItems = f.theme_list_items; themeListLikes = f.theme_list_likes; follows = f.follows; providers = f.providers ?? [:]
    }

    static func shift(_ v: JSONValue, days: Int) -> JSONValue {
        switch v {
        case .string(let s):
            guard s.count >= 10, s.count <= 30, s.first?.isNumber == true, let d = Stamp.date(s) else { return v }
            let to = d.addingTimeInterval(Double(days) * 86400)
            if s.count == 10 { return .string(Stamp.dayString(to)) }
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return .string(f.string(from: to))
        case .array(let a): return .array(a.map { shift($0, days: days) })
        case .object(let o): return .object(o.mapValues { shift($0, days: days) })
        default: return v
        }
    }

    /// the entry as the backend would send it: its work, its person, reactions and replies attached
    func dressed(_ e: Entry, works: [String: Work], people: [String: Profile]) -> Entry {
        var e = e
        e.work = works[e.workId]
        e.profile = people[e.userId]
        e.reactions = reactions.filter { $0.entryId == e.id }
        e.replies = replies.filter { $0.entryId == e.id }.map { r in var r = r; r.profile = people[r.userId]; return r }
            .sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
        return e
    }

    public func snapshot() -> Snapshot {
        let w = Dictionary(works.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var everyone = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        everyone[me.id] = me
        let mine = entries.filter { $0.userId == me.id }.map { dressed($0, works: w, people: everyone) }
            .sorted { ($0.ratedOn, $0.createdAt ?? "") > ($1.ratedOn, $1.createdAt ?? "") }
        let feed = entries.filter { $0.userId != me.id }.map { dressed($0, works: w, people: everyone) }
            .sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
        let upNextId = lists.first { $0.owner == me.id }?.id
        let upNext = listItems.filter { $0.listId == upNextId }.map { i in var i = i; i.work = w[i.workId]; return i }
            .sorted { ($0.addedAt ?? "") > ($1.addedAt ?? "") }
        let nowsDressed = nows.map { n in var n = n; n.work = w[n.workId]; return n }
        var people = everyone; people[me.id] = nil
        return Snapshot(me: me, people: people, works: w, mine: mine, feed: feed, nows: nowsDressed, upNext: upNext,
                        themeLists: themeLists.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }, themeItems: themeListItems,
                        themeLikes: themeListLikes, follows: follows, rooms: rooms, roomMembers: roomMembers,
                        topLists: topLists, topItems: topListItems)
    }
}
