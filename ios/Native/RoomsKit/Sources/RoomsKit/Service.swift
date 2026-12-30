import Foundation

/// Everything the four tabs read, in one load. Phase by phase the screens will ask for
/// more specific things; this is the foundation they start from.
public struct Snapshot: Sendable {
    public var me: Profile
    public var people: [String: Profile]
    public var works: [String: Work]
    /// yours, newest rated first
    public var mine: [Entry] { didSet { mineAt = Self.places(mine) } }
    /// where your latest entry on each title sits, so asking doesn't read your whole log
    private var mineAt: [String: Int] = [:]
    private var partsAt: [String: Int] = [:]
    private static func places(_ es: [Entry]) -> [String: Int] {
        Dictionary(es.enumerated().map { ($1.workId, $0) }, uniquingKeysWith: { a, _ in a })
    }
    /// your people's, newest first, with their work and profile attached
    public var feed: [Entry]
    /// is that everything they've logged, or only the newest of it?
    public var feedWhole = true
    public var nows: [Now]
    public var upNext: [ListItem]
    public var themeLists: [ThemeList]
    public var themeItems: [ThemeListItem]
    public var themeLikes: [ThemeListLike]
    public var follows: [Follow]
    /// who follows you, with when (the bell)
    public var followers: [Follow] = []
    public var rooms: [Room]
    public var roomMembers: [RoomMember]
    public var topLists: [TopList]
    public var topItems: [TopListItem]
    /// false when your ranked orders couldn't be read this time, so nothing may take the
    /// empty answer to mean you never ranked (and seed over your order)
    public var ranksLoaded = true
    /// your scores on seasons and episodes, kept apart from the rest (myParts in index.html)
    public var myParts: [Entry] = [] { didSet { partsAt = Self.places(myParts) } }
    /// episodes you've ticked off
    public var seen: Set<String> = []
    /// your Up next list, once there is one
    public var upNextListId: String?
    /// whole-thing entries of everyone in your rooms, yours too, for For you (roomPicks)
    public var taste: [Entry] = []
    /// lists you saved that somebody else made (theme_list_saves)
    public var savedLists: Set<String> = []
    /// "watch this" both ways, newest first
    public var handovers: [Handover] = []
    public var isDemo = false

    /// what For you reads: the room's entries when loaded, else everything at hand
    public var tasteEntries: [Entry] { taste.isEmpty ? mine + feed : taste }

    public init(me: Profile, people: [String: Profile] = [:], works: [String: Work] = [:], mine: [Entry] = [], feed: [Entry] = [],
                nows: [Now] = [], upNext: [ListItem] = [], themeLists: [ThemeList] = [], themeItems: [ThemeListItem] = [],
                themeLikes: [ThemeListLike] = [], follows: [Follow] = [], rooms: [Room] = [], roomMembers: [RoomMember] = [],
                topLists: [TopList] = [], topItems: [TopListItem] = []) {
        self.me = me; self.people = people; self.works = works; self.mine = mine; self.feed = feed; self.nows = nows
        self.upNext = upNext; self.themeLists = themeLists; self.themeItems = themeItems; self.themeLikes = themeLikes
        self.follows = follows; self.rooms = rooms; self.roomMembers = roomMembers; self.topLists = topLists; self.topItems = topItems
        mineAt = Self.places(mine)
    }

    public func work(_ id: String) -> Work? { works[id] }
    /// a season or episode as the show it's from, wearing its own cover if it has one, and which
    /// part it is: "Season 2" on its own says nothing. Anything else is itself
    public func whole(_ w: Work?) -> (work: Work?, part: String?) {
        guard let w, let p = PartID(w.id), var show = works[p.show] else { return (w, nil) }
        if let c = w.cover, !c.isEmpty { show.cover = c }
        return (show, p.episode.map { "S\(p.season) E\($0)" } ?? p.name)
    }
    /// "The Leftovers · Season 2"
    public func named(_ w: Work?) -> String {
        let (x, part) = whole(w)
        return [x?.title, part].compactMap { $0 }.joined(separator: " · ")
    }
    public func person(_ id: String) -> Profile? { id == me.id ? me : people[id] }
    /// what you're on now
    public var myNow: Now? { nows.filter { $0.userId == me.id }.max { ($0.updatedAt ?? "") < ($1.updatedAt ?? "") } }
    /// what you're partway through, by work
    public func myNow(_ workId: String) -> Now? { nows.first { $0.userId == me.id && $0.workId == workId } }
    public func inUpNext(_ workId: String) -> Bool { upNext.contains { $0.workId == workId } }
    /// your latest entry on a work
    public func myEntry(_ workId: String) -> Entry? {
        if let i = mineAt[workId], !PartID.isPart(workId) { return mine[i] }
        return partsAt[workId].map { myParts[$0] }
    }
    public func logged(_ workId: String) -> Bool { myEntry(workId) != nil }
    /// what your people are on now, newest first
    public var theirNows: [Now] { nows.filter { $0.userId != me.id }.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") } }

    /// seasons and episodes go to myParts, so your journal and ranks are whole things only
    public mutating func splitParts() {
        let all = mine + myParts
        mine = all.filter { !PartID.isPart($0.workId) }
        myParts = all.filter { PartID.isPart($0.workId) }
    }

    /// who you can tell to watch something (can_hand_to): anyone you share a room with, and
    /// anyone you follow who follows you back
    public var handTo: [String] {
        let mates = Set(roomMembers.map(\.userId))
        let back = Set(followers.map(\.follower)).intersection(follows.filter { $0.follower == me.id }.map(\.followee))
        return Array(mates.union(back).subtracting([me.id])).sorted { (person($0)?.handle ?? "") < (person($1)?.handle ?? "") }
    }
    /// what's waiting for you to answer
    public var handedToMe: [Handover] { handovers.filter { $0.recipient == me.id && $0.actedAt == nil } }
    /// who you've already told about a work
    public func toldAbout(_ workId: String) -> Set<String> {
        Set(handovers.filter { $0.sender == me.id && $0.workId == workId }.map(\.recipient))
    }

    public func items(of list: ThemeList) -> [ThemeListItem] {
        themeItems.filter { $0.listId == list.id }.sorted { ($0.position ?? .max, $0.addedAt ?? "") < ($1.position ?? .max, $1.addedAt ?? "") }
    }
}

/// runs fetched by themselves: somebody's from their page or a link, or found by a search
public struct RunsFound: Sendable {
    public var lists: [ThemeList]
    public var items: [ThemeListItem]
    public var likes: [ThemeListLike]
    public var works: [Work]
    public var people: [Profile]
    public init(lists: [ThemeList] = [], items: [ThemeListItem] = [], likes: [ThemeListLike] = [], works: [Work] = [], people: [Profile] = []) {
        self.lists = lists; self.items = items; self.likes = likes; self.works = works; self.people = people
    }
}

extension Snapshot {
    /// put these in, in place of any older copy of the same runs
    public mutating func add(_ r: RunsFound) {
        let ids = Set(r.lists.map(\.id))
        themeLists.removeAll { ids.contains($0.id) }
        themeItems.removeAll { ids.contains($0.listId) }
        themeLikes.removeAll { ids.contains($0.listId) }
        themeLists += r.lists; themeItems += r.items; themeLikes += r.likes
        for w in r.works where works[w.id] == nil { works[w.id] = w }
        for p in r.people where people[p.id] == nil { people[p.id] = p }
    }
}

/// what an invite shows before you join
public struct RoomPeek: Codable, Sendable, Equatable {
    public var name: String
    public var members: Int
    public var handles: [String]
    public init(name: String, members: Int, handles: [String]) { self.name = name; self.members = members; self.handles = handles }
}

public enum SignInResult: Sendable, Equatable {
    case signedIn(userId: String)
    /// signUp gives no session while Supabase confirms addresses by email
    case confirmByEmail
}

/// The app talks to this, never to Supabase directly, so the demo can stand in for it.
public protocol RoomsService: Sendable {
    var isDemo: Bool { get }
    /// the signed-in user's id, if a session survives from last time
    func restore() async -> String?
    func signIn(email: String, password: String) async throws -> SignInResult
    func signUp(email: String, password: String) async throws -> SignInResult
    func sendCode(email: String) async throws
    func verifyCode(email: String, code: String) async throws -> SignInResult
    func signOut() async
    /// nil: signed in but no handle yet
    func profile(id: String) async throws -> Profile?
    func claimHandle(userId: String, handle: String) async throws -> Profile
    /// everything the tabs read. A part that couldn't be read this time stays as it was in
    /// `keeping`, so a bad connection never empties a list
    func snapshot(for me: Profile, keeping was: Snapshot?) async throws -> Snapshot

    // MARK: logging

    /// where titles come from
    var catalog: Catalog { get }
    /// the full work saved to works, ready to be logged or listed (ensureWork). A season or
    /// an episode goes in after the things it belongs to, so pass those as `parents`.
    func ensureWork(_ w: Work, parents: [Work]) async throws -> Work
    /// these people's entries on a work, newest first: yours and your people's
    func entries(forWork id: String, by people: [String]) async throws -> [Entry]
    /// insert, or update `editId`; gives back the saved entry
    func save(_ draft: EntryDraft, userId: String, editId: String?) async throws -> Entry
    func deleteEntry(id: String) async throws
    /// on or off your Up next; gives back the list's id
    @discardableResult func setUpNext(_ workId: String, on: Bool, userId: String, listId: String?) async throws -> String
    /// start something, or say where you're up to. `started` is false the first time.
    func startNow(_ workId: String, at: String?, userId: String, started: Bool) async throws
    func stopNow(_ workId: String, userId: String) async throws
    /// tick an episode off, or untick it
    func setSeen(_ workId: String, on: Bool, userId: String) async throws
    /// tell people to watch it (handovers); anyone already told is skipped
    func handOver(_ workId: String, to people: [String], note: String?, userId: String) async throws
    /// yes or no to one you were sent
    func answerHandover(_ id: String, accepted: Bool) async throws

    // MARK: the Feed

    /// the newest public posts from anyone, however old (the Everyone feed)
    func everyone(userId: String) async throws -> [Entry]
    /// these people's logs from before then, newest first: further down a feed
    func older(than before: String, by people: [String], limit: Int) async throws -> [Entry]
    /// everything these people logged since that day (yyyy-MM-dd), and every season and episode
    /// they've scored, for a room's awards
    func month(of people: [String], since: String) async throws -> [Entry]

    /// your one reaction to an entry: "like", "laugh", "wow" or "cry"; nil takes it back
    func react(entryId: String, kind: String?, userId: String) async throws
    func reply(entryId: String, body: String, userId: String) async throws -> Reply
    func deleteReply(id: String) async throws

    // MARK: Lists

    /// a new list of yours, empty or with its first thing on
    func newList(title: String, first: String?, userId: String) async throws -> ThemeList
    func addToList(_ listId: String, workId: String, userId: String, position: Int) async throws
    func removeFromList(_ listId: String, workId: String) async throws
    /// its name, line, numbers, who can add and end date; yours only
    func updateList(_ list: ThemeList) async throws
    /// where things sit on a run of yours, by work
    func moveOnList(_ listId: String, to positions: [String: Int]) async throws
    /// gone for everyone; what's on it stays in your log
    func deleteList(_ listId: String) async throws
    /// runs by id, with what's on them
    func runs(ids: [String]) async throws -> RunsFound
    /// anybody's runs by their name
    func findRuns(_ query: String) async throws -> RunsFound
    func likeList(_ listId: String, on: Bool, userId: String) async throws
    func saveList(_ listId: String, on: Bool, userId: String) async throws

    // MARK: Library

    /// your order of a kind, best first, saved whole (persistRank); makes the list the first
    /// time and gives back its id
    @discardableResult func saveRank(_ kind: Kind, items: [String], userId: String, listId: String?) async throws -> String
    /// Up next in the order you put it (saveOrder)
    func arrangeUpNext(listId: String, order: [String]) async throws

    // MARK: You and other people

    /// your handle (claim_handle when it changes), bio and character
    func updateProfile(userId: String, handle: String, bio: String?, avatar: Avatar?) async throws -> Profile
    /// someone's page: their entries, lists and four
    func profilePage(id: String) async throws -> ProfilePage
    func setFollow(_ id: String, on: Bool, userId: String) async throws
    /// block_them: you stop seeing each other, and any follow between you goes
    func block(_ id: String, userId: String) async throws
    func unblock(_ id: String, userId: String) async throws
    /// who you've blocked
    func blocked(userId: String) async throws -> [Profile]
    /// `entry`: the post it's about, when it's a post or a reply on one (reports.about_entry); `list`: the run it's about
    func report(user id: String, entry: String?, list: String?, reason: String, note: String?, userId: String) async throws
    /// close your account for good (delete_me)
    func deleteMe() async throws
    /// everything your account holds, as readable JSON (export_me)
    func exportMe() async throws -> Data
    /// your logs that were for your rooms, shown to everyone; "Just me" stays yours. How many
    func openMyLogs() async throws -> Int

    // MARK: rooms

    /// a new room with you in it (create_room)
    func createRoom(name: String) async throws -> Room
    /// into a room by its code (join_room)
    func joinRoom(code: String) async throws -> Room
    /// out of a room; the last one out closes it (leave_room)
    func leaveRoom(_ roomId: String) async throws
    /// a new code for a room you opened; the old one stops working (room_new_code)
    func newRoomCode(_ roomId: String) async throws -> Room
    /// a new name for a room you opened (rename_room)
    func renameRoom(_ roomId: String, name: String) async throws -> Room
    /// someone out of a room you opened; they can't come back with its code (room_remove_member)
    func removeMember(_ roomId: String, userId: String) async throws
    /// the room's cut-out symbol, one of Symbols.rooms; anyone in it can (set_room_symbol)
    func setRoomSymbol(_ roomId: String, symbol: String) async throws
    /// what two or more of a room have on Up next, among those who share theirs with it (room_wants)
    func roomWants(_ roomId: String) async throws -> RoomWants
    /// share your Up next with a room, or stop (set_share_next)
    func setShareNext(_ roomId: String, on: Bool) async throws
    /// anybody by their handle, closest first (find_people)
    func findPeople(_ query: String) async throws -> [Profile]
    /// a room by its code, before you're in it: its name and who's there (peek_room)
    func peekRoom(code: String) async -> RoomPeek?
    /// whose handle it is (handles)
    func personId(handle: String) async -> String?

    // MARK: your AI

    /// keys you've made and not revoked, newest first
    func aiKeys() async throws -> [AIKey]
    /// a new key (create_ai_key); the key itself comes back this once
    func makeAIKey(label: String, canRead: Bool) async throws -> String
    func revokeAIKey(_ id: String) async throws
    /// picks waiting for you, oldest first
    func aiPicks() async throws -> [AIPick]
    /// taken or let go (decide_ai_pick)
    func decideAIPick(_ id: String, taken: Bool) async throws

    // MARK: the phone

    /// this phone's push address, so the worker can reach it (push_save)
    func savePush(token: String) async throws
    /// stop pushing to this phone (pushOff)
    func dropPush(token: String) async throws
    /// a notification to a room you're in, or to one of your people (notify in index.html).
    /// The worker checks who it may go to and that it says who sent it. Never in the way: if it
    /// doesn't go, nothing else stops
    func tell(_ n: Ping) async
}

public struct Ping: Encodable, Equatable, Sendable {
    public var room: String?
    /// more than one room, told in one go, so someone in two of them hears it once
    public var rooms: [String]?
    public var to: String?
    public var title: String
    public var body: String
    public var tag: String
    /// "activity" is what someone can turn off for a room
    public var kind: String?
    public var url: String

    static let home = "https://dontdateleos.github.io/Rooms/"

    /// your rooms hear what you finished: "mo watched Heat", "★★★★½ · “…”". Spoilers stay hidden,
    /// and the next one replaces it, so a busy evening is one notification
    /// `quiet` when someone in there is partway through it: it says that you've finished, not what
    /// you made of it
    public static func logged(_ w: Work, score: Int, note: String?, by handle: String, room: String, quiet: Bool = false) -> Ping {
        if quiet {
            return Ping(room: room, title: "\(handle) \(w.kind.verb.lowercased()) \(w.title)", body: "What they made of it is in the app.",
                        tag: "log-" + room, kind: "activity", url: home + "#room=" + room)
        }
        let words = String(Feed.noteText(note).prefix(90))
        let stars = String(repeating: "★", count: score / 2) + (score % 2 == 1 ? "½" : "")
        return Ping(room: room, title: "\(handle) \(w.kind.verb.lowercased()) \(w.title)", body: stars + (words.isEmpty ? "" : " · “\(words)”"),
                    tag: "log-" + room, kind: "activity", url: home + "#room=" + room)
    }
    public static func reacted(_ kind: String, to e: Entry, title: String?, by handle: String) -> Ping {
        Ping(to: e.userId, title: "\(handle) \(ReactionKind.verb(kind)) what you said", body: "About \(title ?? "something you logged").",
             tag: "like-" + e.id, url: home + "#bell")
    }
    public static func replied(_ body: String, to e: Entry, by handle: String) -> Ping {
        Ping(to: e.userId, title: "\(handle) replied", body: String(Feed.noteText(body).prefix(140)), tag: "reply-" + e.id, url: home + "#bell")
    }
    public static func joined(_ r: Room, by handle: String) -> Ping {
        Ping(room: r.id, title: "\(handle) came into \(r.name)", body: "Say hello.", tag: "join-" + r.id, kind: "activity", url: home + "#room=" + r.id)
    }
}

extension Ping {
    /// the same news for all of these rooms
    public func toRooms(_ ids: [String]) -> Ping { var p = self; if ids.count > 1 { p.rooms = ids }; return p }
}

extension RoomsService {
    public func snapshot(for me: Profile) async throws -> Snapshot { try await snapshot(for: me, keeping: nil) }

    /// what a reply has to pass before it goes
    public static func replyProblem(_ body: String) -> String? {
        let t = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "Say something first." }
        if t.count > 600 { return "That's a bit long. Keep it under 600." }
        if NameFilter.willNotPost(t) { return "That word doesn't go up here. Say it another way." }
        return nil
    }

    /// what a room's name has to pass
    public static func roomProblem(_ name: String) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "It needs a name" }
        if t.count > 40 { return "Keep it under 40." }
        if NameFilter.willNotName(t) { return NameFilter.refusal }
        return nil
    }

    /// a run's line, up to 300 letters
    public static func listNoteProblem(_ note: String) -> String? {
        if note.count > 300 { return "Keep the line under 300." }
        return NameFilter.willNotPost(note) ? "That word doesn't go up here. Say it another way." : nil
    }
    /// what a list's name has to pass
    public static func listProblem(_ title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "It needs a name" }
        if t.count > 60 { return "Keep it under 60." }
        if NameFilter.willNotName(t) { return "That name doesn't go up here. Everyone in the room has to read it." }
        return nil
    }
}

public enum RoomsError: LocalizedError, Equatable {
    case message(String)
    public var errorDescription: String? { if case .message(let m) = self { return m }; return nil }

    /// Supabase's wording, said the way the web app says it (`said` in renderAuth)
    public static func plain(_ e: Error) -> String {
        let m = (e as? LocalizedError)?.errorDescription ?? "\(e)"
        let l = m.lowercased()
        if l.contains("invalid login") { return "That email and password don't match." }
        if l.contains("already registered") { return "There's already an account on that email. Sign in instead." }
        if l.contains("not confirmed") { return "Confirm the account from your email first." }
        if l.contains("expired") || l.contains("invalid") && l.contains("token") { return "That code didn't work. Try another." }
        if l.contains("duplicate") || l.contains("unique") { return "Someone already has that one." }
        if l.contains("offline") || l.contains("network connection") { return "You're offline." }
        return m
    }
}
