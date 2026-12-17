import Foundation

/// Everything the four tabs read, in one load. Phase by phase the screens will ask for
/// more specific things; this is the foundation they start from.
public struct Snapshot: Sendable {
    public var me: Profile
    public var people: [String: Profile]
    public var works: [String: Work]
    /// yours, newest rated first
    public var mine: [Entry]
    /// your people's, newest first, with their work and profile attached
    public var feed: [Entry]
    public var nows: [Now]
    public var upNext: [ListItem]
    public var themeLists: [ThemeList]
    public var themeItems: [ThemeListItem]
    public var themeLikes: [ThemeListLike]
    public var follows: [Follow]
    public var rooms: [Room]
    public var roomMembers: [RoomMember]
    public var topLists: [TopList]
    public var topItems: [TopListItem]

    public init(me: Profile, people: [String: Profile] = [:], works: [String: Work] = [:], mine: [Entry] = [], feed: [Entry] = [],
                nows: [Now] = [], upNext: [ListItem] = [], themeLists: [ThemeList] = [], themeItems: [ThemeListItem] = [],
                themeLikes: [ThemeListLike] = [], follows: [Follow] = [], rooms: [Room] = [], roomMembers: [RoomMember] = [],
                topLists: [TopList] = [], topItems: [TopListItem] = []) {
        self.me = me; self.people = people; self.works = works; self.mine = mine; self.feed = feed; self.nows = nows
        self.upNext = upNext; self.themeLists = themeLists; self.themeItems = themeItems; self.themeLikes = themeLikes
        self.follows = follows; self.rooms = rooms; self.roomMembers = roomMembers; self.topLists = topLists; self.topItems = topItems
    }

    public func work(_ id: String) -> Work? { works[id] }
    public func person(_ id: String) -> Profile? { id == me.id ? me : people[id] }
    /// what you're on now
    public var myNow: Now? { nows.filter { $0.userId == me.id }.max { ($0.updatedAt ?? "") < ($1.updatedAt ?? "") } }
    public func items(of list: ThemeList) -> [ThemeListItem] {
        themeItems.filter { $0.listId == list.id }.sorted { ($0.position ?? .max, $0.addedAt ?? "") < ($1.position ?? .max, $1.addedAt ?? "") }
    }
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
    func snapshot(for me: Profile) async throws -> Snapshot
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
