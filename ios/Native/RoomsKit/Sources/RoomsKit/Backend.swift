import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Supabase

/// The real thing: Supabase for data and auth. The anon key is public by design (row level
/// security does the guarding) and is the same one index.html ships. The service key never
/// goes in the app.
public final class SupabaseService: RoomsService, @unchecked Sendable {
    public static let url = URL(string: "https://caaxycmobhssxclrakim.supabase.co")!
    public static let anonKey = "sb_publishable_zvZhatlvUg6F_CDzTmxX9A_Vlv0n3PX"
    /// the entry select the app uses everywhere (ENTRY_SEL in index.html)
    /// enough of an entry to read taste from
    /// how many of your people's newest logs come with the snapshot
    static let feedSize = 150
    public static let tasteSelect = "id,user_id,work_id,rated_on,score,context,created_at,private,works(*)"
    public static let entrySelect = "id,user_id,work_id,rated_on,score,note,loved,breakdown,context,created_at,room_only,private,part,profiles!entries_user_id_fkey(id,handle,bio,avatar),works(*),reactions(*),replies(id,user_id,body,created_at,profiles(id,handle,avatar))"

    public let client: SupabaseClient
    /// Up next's list being found or made (shelfId)
    private let shelfLock = NSLock()
    private var shelfJob: (user: String, job: Task<String, Error>)?
    public var isDemo: Bool { false }

    public init(client: SupabaseClient? = nil) {
        #if os(Linux)
        // the tests' machine has no keychain; the app always does
        let auth = SupabaseClientOptions.AuthOptions(storage: MemoryStorage(), emitLocalSessionAsInitialSession: true)
        #else
        let auth = SupabaseClientOptions.AuthOptions(emitLocalSessionAsInitialSession: true)
        #endif
        self.client = client ?? SupabaseClient(supabaseURL: Self.url, supabaseKey: Self.anonKey, options: .init(auth: auth))
    }

    // MARK: auth

    public func restore() async -> String? {
        if let s = try? await client.auth.session, !s.isExpired { return s.user.id.uuidString.lowercased() }
        // no signal to refresh it with: the saved session is still yours, and refreshes once
        // the line is back. A session that's really over fails on the first read and signs out
        return client.auth.currentSession?.user.id.uuidString.lowercased()
    }

    public func signIn(email: String, password: String) async throws -> SignInResult {
        let s = try await client.auth.signIn(email: email, password: password)
        return .signedIn(userId: s.user.id.uuidString.lowercased())
    }

    public func signUp(email: String, password: String) async throws -> SignInResult {
        let r = try await client.auth.signUp(email: email, password: password)
        guard let s = r.session else { return .confirmByEmail }
        return .signedIn(userId: s.user.id.uuidString.lowercased())
    }

    public func sendCode(email: String) async throws {
        try await client.auth.signInWithOTP(email: email)
    }

    public func verifyCode(email: String, code: String) async throws -> SignInResult {
        let r = try await client.auth.verifyOTP(email: email, token: code, type: .email)
        guard let s = r.session else { throw RoomsError.message("That code didn't work. Try another.") }
        return .signedIn(userId: s.user.id.uuidString.lowercased())
    }

    public func signOut() async { try? await client.auth.signOut() }

    // MARK: you

    public func profile(id: String) async throws -> Profile? {
        let rows: [Profile] = try await client.from("profiles").select("id,handle,bio,avatar,created_at").eq("id", value: id).limit(1).execute().value
        guard var me = rows.first else { return nil }
        // asked for on its own, as loadMe does, so a missing column costs the goals and not you
        struct G: Decodable { var goals: JSONValue? }
        if let g: [G] = try? await client.from("profiles").select("goals").eq("id", value: id).limit(1).execute().value { me.goals = g.first?.goals ?? nil }
        return me
    }

    public func claimHandle(userId: String, handle: String) async throws -> Profile {
        let h = handle.lowercased().trimmingCharacters(in: .whitespaces)
        if let problem = NameFilter.handleProblem(h) { throw RoomsError.message(problem) }
        // a handle you used to have stays yours (see handleTaken in index.html)
        struct Holder: Decodable { var owner: String }
        let held: [Holder] = (try? await client.from("handles").select("owner").eq("handle", value: h).limit(1).execute().value) ?? []
        if let o = held.first?.owner, o.lowercased() != userId.lowercased() { throw RoomsError.message("Someone already has that one.") }
        try await client.from("profiles").insert(["id": userId, "handle": h]).execute()
        _ = try? await client.from("handles").insert(["handle": h, "owner": userId]).execute()
        guard let me = try await profile(id: userId) else { throw RoomsError.message("Couldn't save that. Try again.") }
        return me
    }

    // MARK: the tabs

    public func snapshot(for me: Profile, keeping was: Snapshot?) async throws -> Snapshot {
        let db = client
        // what a part falls back to when it can't be read: what you had, if it's still you
        let was = was?.me.id == me.id ? was : nil
        // every one of yours, however many: what isn't here drops out of your Journal and your
        // order, and saving the order would then lose its place for good
        async let mine: [Entry] = Self.pages { from, to in
            try await db.from("entries").select(Self.entrySelect).eq("user_id", value: me.id)
                .order("rated_on", ascending: false).order("created_at", ascending: false).order("id").range(from: from, to: to).execute().value
        }
        // yours on their own, so a busy room can't push what you're on off the end
        async let myNows: [Now] = db.from("nows").select("*,works(*)").eq("user_id", value: me.id).order("updated_at", ascending: false).execute().value
        async let nows: [Now] = db.from("nows").select("*,works(*)").neq("user_id", value: me.id).order("updated_at", ascending: false).limit(200).execute().value
        async let follows: [Follow] = db.from("follows").select("follower,followee").eq("follower", value: me.id).execute().value
        async let followers: [Follow] = db.from("follows").select("follower,followee,created_at").eq("followee", value: me.id)
            .order("created_at", ascending: false).limit(500).execute().value
        // the newest runs from anyone, and every one of yours, so an old run of yours can't
        // fall off the end
        async let themeLists: [ThemeList] = db.from("theme_lists").select("*").order("updated_at", ascending: false).limit(60).execute().value
        async let myThemeLists: [ThemeList] = db.from("theme_lists").select("*").eq("owner", value: me.id).order("updated_at", ascending: false).limit(300).execute().value
        async let members: [RoomMember] = db.from("room_members").select("room_id,user_id,joined_at").eq("user_id", value: me.id).execute().value
        async let lists: [UserList] = db.from("lists").select("id,owner,name,created_at").eq("owner", value: me.id).order("created_at").limit(1).execute().value
        async let tops: [TopList] = db.from("top_lists").select("id,owner,name").eq("owner", value: me.id).execute().value
        async let seen: [Seen] = Self.pages { from, to in
            try await db.from("seen").select("user_id,work_id").eq("user_id", value: me.id).order("work_id").range(from: from, to: to).execute().value
        }
        // row level security gives back only the ones you sent or were sent
        async let hands: [Handover] = db.from("handovers").select("id,sender,recipient,work_id,note,created_at,acted_at,accepted,works(*)")
            .order("created_at", ascending: false).limit(100).execute().value

        var snap = Snapshot(me: me)
        snap.mine = try await mine
        // in small steps, each with its type said: as one line it's more than the compiler will take on
        let hadNows: [Now] = was?.nows ?? []
        let mineNow: [Now] = (try? await myNows) ?? hadNows.filter { $0.userId == me.id }
        let theirsNow: [Now] = (try? await nows) ?? hadNows.filter { $0.userId != me.id }
        snap.nows = mineNow + theirsNow
        snap.follows = (try? await follows) ?? was?.follows ?? []
        snap.followers = (try? await followers) ?? was?.followers ?? []
        let hadRuns: [ThemeList] = was?.themeLists ?? []
        let ownRuns: [ThemeList] = (try? await myThemeLists) ?? hadRuns.filter { $0.owner == me.id }
        let ownIds = Set(ownRuns.map(\.id))
        let newestRuns: [ThemeList] = (try? await themeLists) ?? hadRuns
        snap.themeLists = ownRuns + newestRuns.filter { !ownIds.contains($0.id) && $0.owner != me.id }
        let hadMembers: [RoomMember] = was?.roomMembers ?? []
        let gotRooms: [RoomMember]? = try? await members
        let myRooms: [RoomMember] = gotRooms ?? hadMembers.filter { $0.userId == me.id }
        let gotLists = try? await lists
        let upNextList = gotLists?.first
        // an order that couldn't be read is the one you had, and never looks like having none
        do { snap.topLists = try await tops } catch { snap.topLists = was?.topLists ?? []; snap.ranksLoaded = was?.ranksLoaded ?? false }
        let gotSeen: [Seen]? = try? await seen
        if let gotSeen { snap.seen = Set(gotSeen.map(\.workId)) } else { snap.seen = was?.seen ?? [] }
        snap.handovers = (try? await hands) ?? was?.handovers ?? []
        snap.upNextListId = gotLists == nil ? was?.upNextListId : upNextList?.id

        async let upNext: [ListItem] = Self.items(db, of: upNextList)
        let listIds = snap.themeLists.map(\.id)
        async let items: [ThemeListItem] = Self.runItems(db, listIds)
        async let likes: [ThemeListLike] = listIds.isEmpty ? [] : db.from("theme_list_likes").select("list_id,user_id").in("list_id", values: listIds).execute().value
        let roomIds = myRooms.map(\.roomId)
        async let rooms: [Room] = roomIds.isEmpty ? [] : db.from("rooms").select("id,name,code,created_by,symbol").in("id", values: roomIds).execute().value
        async let roomPeople: [RoomMember] = roomIds.isEmpty ? [] : db.from("room_members").select("room_id,user_id,joined_at").in("room_id", values: roomIds).execute().value
        let topIds = snap.topLists.map(\.id)
        async let topItems: [TopListItem] = topIds.isEmpty ? [] : Self.pages { from, to in
            try await db.from("top_list_items").select("top_list_id,work_id,rank").in("top_list_id", values: topIds)
                .order("top_list_id").order("work_id").range(from: from, to: to).execute().value
        }

        let gotNext: [ListItem]? = try? await upNext
        let hadNext: [ListItem] = was?.upNext ?? []
        snap.upNext = gotLists == nil ? hadNext : gotNext ?? hadNext
        let hadItems: [ThemeListItem] = was?.themeItems ?? [], hadLikes: [ThemeListLike] = was?.themeLikes ?? []
        snap.themeItems = (try? await items) ?? hadItems.filter { listIds.contains($0.listId) }
        snap.themeLikes = (try? await likes) ?? hadLikes.filter { listIds.contains($0.listId) }
        snap.rooms = (try? await rooms) ?? was?.rooms ?? []
        snap.roomMembers = (try? await roomPeople) ?? was?.roomMembers ?? []
        do { snap.topItems = try await topItems } catch {
            snap.topLists = was?.topLists ?? snap.topLists; snap.topItems = was?.topItems ?? []; snap.ranksLoaded = was?.ranksLoaded ?? false
        }

        // Feed: the newest from the people you follow and share a room with. Row level
        // security lets every public entry through, so asking for everyone's newest would
        // fill up with strangers once the app has them
        let myPeople = Array(Set(snap.follows.map(\.followee) + snap.roomMembers.map(\.userId)).subtracting([me.id]))
        // what they brought in from another app is history, not news, and a big import would
        // push everyone else out of the newest 150
        snap.feed = myPeople.isEmpty ? [] : try await db.from("entries").select(Self.entrySelect).in("user_id", values: myPeople)
            .is("context->imported", value: nil).order("created_at", ascending: false).limit(Self.feedSize).execute().value
        snap.feedWhole = snap.feed.count < Self.feedSize

        // For you reads every room member's whole-thing scores (roomPicks); lists you
        // saved, and the handles of whoever made the lists, come with them
        let memberIds = Array(Set(snap.roomMembers.map(\.userId)))
        async let taste: [Entry] = memberIds.isEmpty ? [] : Self.pages(upTo: 3000) { from, to in
            // newest first, so a room's year is whole even when someone brings in a long log
            try await db.from("entries").select(Self.tasteSelect)
                .in("user_id", values: memberIds).eq("part", value: false).eq("private", value: false)
                .order("rated_on", ascending: false).order("id").range(from: from, to: to).execute().value
        }
        struct Save: Decodable { var list_id: String }
        async let saves: [Save] = db.from("theme_list_saves").select("list_id").eq("user_id", value: me.id).execute().value
        async let theirRuns: [ThemeList] = myPeople.isEmpty ? [] : db.from("theme_lists").select("*").in("owner", values: myPeople)
            .order("updated_at", ascending: false).limit(100).execute().value
        snap.taste = (try? await taste) ?? was?.taste ?? []
        let gotSaves: [Save]? = try? await saves
        if let gotSaves { snap.savedLists = Set(gotSaves.map(\.list_id)) } else { snap.savedLists = was?.savedLists ?? [] }
        // your people's runs come whole, however many strangers have moved one since
        var had = Set(snap.themeLists.map(\.id))
        var more = ((try? await theirRuns) ?? []).filter { had.insert($0.id).inserted }
        let missing = snap.savedLists.subtracting(had)
        if !missing.isEmpty, let saved: [ThemeList] = try? await db.from("theme_lists").select("*").in("id", values: Array(missing)).execute().value { more += saved }
        if !more.isEmpty {
            let ids = more.map(\.id)
            async let moreItems = Self.runItems(db, ids)
            async let moreLikes: [ThemeListLike] = db.from("theme_list_likes").select("list_id,user_id").in("list_id", values: ids).execute().value
            snap.themeLists += more
            snap.themeItems += (try? await moreItems) ?? []
            snap.themeLikes += (try? await moreLikes) ?? []
        }
        snap.collect()
        for e in snap.taste { if let w = e.work, snap.works[w.id] == nil { snap.works[w.id] = w } }
        // and the show behind each season or episode someone logged, for its name
        let shows = snap.feed.compactMap { PartID($0.workId)?.show }
        let listWorks = Set(snap.themeItems.map(\.workId) + shows).subtracting(snap.works.keys)
        let owners = Set(snap.themeLists.map(\.owner) + snap.roomMembers.map(\.userId) + snap.followers.map(\.follower)).subtracting(snap.people.keys).subtracting([me.id])
        async let lw: [Work] = Self.works(db, Array(listWorks))
        async let op: [Profile] = owners.isEmpty ? [] : db.from("profiles").select("id,handle,bio,avatar").in("id", values: Array(owners)).execute().value
        for w in (try? await lw) ?? [] { snap.works[w.id] = w }
        for p in (try? await op) ?? [] { snap.people[p.id] = p }
        snap.splitParts()
        return snap
    }
}

// MARK: logging

extension SupabaseService {
    public var catalog: Catalog { WorkerCatalog() }

    public func ensureWork(_ w: Work, parents: [Work]) async throws -> Work {
        if PartID.isPart(w.id) {
            // the chain goes in from the top: an episode's foreign key points at its season
            for it in parents + [w] { try await client.from("works").upsert(WorkRow(it)).execute() }
            return w
        }
        let full = w.credits == nil ? await catalog.detail(w) : w
        try await client.from("works").upsert(WorkRow(full)).execute()
        return full
    }

    public func entries(forWork id: String, by people: [String]) async throws -> [Entry] {
        // asked for by name: the newest from anyone would be strangers, with yours off the end
        var out: [Entry] = []
        for start in stride(from: 0, to: people.count, by: 80) {
            out += try await client.from("entries").select(Self.entrySelect).eq("work_id", value: id)
                .in("user_id", values: Array(people[start..<min(start + 80, people.count)]))
                .order("created_at", ascending: false).limit(200).execute().value as [Entry]
        }
        return people.count <= 80 ? out : out.sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
    }

    public func save(_ draft: EntryDraft, userId: String, editId: String?) async throws -> Entry {
        if let p = draft.problem { throw RoomsError.message(p) }
        var row = EntryRow(draft: draft, userId: userId)
        if let editId {
            return try await client.from("entries").update(row).eq("id", value: editId).select(Self.entrySelect).single().execute().value
        }
        // the id is the phone's own, so one whose answer was lost and is sent again lands on itself
        if let id = draft.id {
            row.id = id
            return try await client.from("entries").upsert(row, onConflict: "id").select(Self.entrySelect).single().execute().value
        }
        return try await client.from("entries").insert(row).select(Self.entrySelect).single().execute().value
    }

    public func deleteEntry(id: String) async throws {
        try await client.from("entries").delete().eq("id", value: id).execute()
    }

    /// finding (or making) Up next's list, shared by every call at once: two quick adds by
    /// someone new would otherwise make two lists
    private func shelfId(_ userId: String) async throws -> String {
        let job: Task<String, Error> = shelfLock.withLock {
            if let s = shelfJob, s.user == userId { return s.job }
            let client = self.client
            let t = Task<String, Error> {
                let have: [UserList] = try await client.from("lists").select("id,owner,name,created_at").eq("owner", value: userId)
                    .order("created_at").limit(1).execute().value
                if let id = have.first?.id { return id }
                let made: UserList = try await client.from("lists").insert(["owner": userId, "name": "the shelf"])
                    .select("id,owner,name,created_at").single().execute().value
                return made.id
            }
            shelfJob = (userId, t)
            return t
        }
        do { return try await job.value }
        catch { shelfLock.withLock { shelfJob = nil }; throw error }
    }

    @discardableResult
    public func setUpNext(_ workId: String, on: Bool, userId: String, listId: String?) async throws -> String {
        let list: String
        if let listId { list = listId } else { list = try await shelfId(userId) }
        if on { try await client.from("list_items").upsert(["list_id": list, "work_id": workId]).execute() }
        else { try await client.from("list_items").delete().eq("list_id", value: list).eq("work_id", value: workId).execute() }
        return list
    }

    public func startNow(_ workId: String, at: String?, userId: String, started: Bool) async throws {
        let row = NowRow(user_id: userId, work_id: workId, at: at, updated_at: Stamp.now(), started_on: started ? nil : Stamp.today())
        try await client.from("nows").upsert(row).execute()
    }

    public func stopNow(_ workId: String, userId: String) async throws {
        try await client.from("nows").delete().eq("user_id", value: userId).eq("work_id", value: workId).execute()
    }

    public func handOver(_ workId: String, to people: [String], note: String?, userId: String) async throws {
        struct Row: Encodable { var sender: String; var recipient: String; var work_id: String; var note: String? }
        let n = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = people.filter { $0 != userId }.map { Row(sender: userId, recipient: $0, work_id: workId, note: n?.isEmpty == false ? n : nil) }
        guard !rows.isEmpty else { return }
        // one at a time: someone who has blocked you turns theirs down, and that mustn't
        // stop the rest. It only fails if none of them went
        var went: [Row] = []
        var lastError: Error?
        for r in rows {
            do {
                try await client.from("handovers").upsert([r], onConflict: "sender,recipient,work_id", ignoreDuplicates: true).execute()
                went.append(r)
            } catch { lastError = error }
        }
        if went.isEmpty, let lastError { throw lastError }
        // a notification for each of them; the worker writes the words from the saved
        // handover, so all that goes is who and what. Never in the way if it doesn't go
        for r in went { await push(try? JSONEncoder().encode(["to": r.recipient, "handover_work": workId])) }
    }

    public func answerHandover(_ id: String, accepted: Bool) async throws {
        struct Row: Encodable { var accepted: Bool; var acted_at: String }
        try await client.from("handovers").update(Row(accepted: accepted, acted_at: Stamp.now())).eq("id", value: id).execute()
    }

    public func setSeen(_ workId: String, on: Bool, userId: String) async throws {
        if on { try await client.from("seen").upsert(["user_id": userId, "work_id": workId]).execute() }
        else { try await client.from("seen").delete().eq("user_id", value: userId).eq("work_id", value: workId).execute() }
    }
}

// MARK: the Feed

extension SupabaseService {
    struct ReactionRow: Encodable {
        var entry_id: String; var user_id: String; var kind: String?
        func encode(to encoder: Encoder) throws {
            enum K: String, CodingKey { case entry_id, user_id, kind }
            var c = encoder.container(keyedBy: K.self)
            try c.encode(entry_id, forKey: .entry_id); try c.encode(user_id, forKey: .user_id); try c.encode(kind, forKey: .kind)
        }
    }

    public func react(entryId: String, kind: String?, userId: String) async throws {
        guard let kind else {
            try await client.from("reactions").delete().eq("entry_id", value: entryId).eq("user_id", value: userId).execute()
            return
        }
        // one row per person per entry, so a change of face is an upsert, never a delete
        // that a failed insert could leave behind
        try await client.from("reactions").upsert(ReactionRow(entry_id: entryId, user_id: userId, kind: kind == "like" ? nil : kind),
                                                  onConflict: "entry_id,user_id").execute()
    }

    public func reply(entryId: String, body: String, userId: String) async throws -> Reply {
        if let p = Self.replyProblem(body) { throw RoomsError.message(p) }
        return try await client.from("replies").insert(["entry_id": entryId, "user_id": userId, "body": body.trimmingCharacters(in: .whitespacesAndNewlines)])
            .select("id,entry_id,user_id,body,created_at,profiles(id,handle,avatar)").single().execute().value
    }

    public func deleteReply(id: String) async throws {
        try await client.from("replies").delete().eq("id", value: id).execute()
    }
}

// MARK: Lists

extension SupabaseService {
    @discardableResult
    public func saveRank(_ kind: Kind, items: [String], userId: String, listId: String?) async throws -> String {
        var id = listId
        if id == nil {
            struct Row: Encodable { var owner: String; var name: String }
            let t: TopList = try await client.from("top_lists").upsert(Row(owner: userId, name: Rank.listName(kind)), onConflict: "owner,name")
                .select("id,owner,name").single().execute().value
            id = t.id
        }
        guard let id else { throw RoomsError.message("Couldn't save your order") }
        // the new order goes over the old one and only then does what's left out go, so losing
        // the signal halfway never leaves you with no order at all
        let db = client, list = id
        var seen = Set<String>()
        let order = items.filter { seen.insert($0).inserted }
        if !order.isEmpty {
            try await db.from("top_list_items")
                .upsert(order.enumerated().map { TopListItem(topListId: list, workId: $1, rank: $0 + 1) }, onConflict: "top_list_id,work_id").execute()
        }
        struct Held: Decodable, Sendable { var work_id: String }
        let held: [Held] = try await Self.pages { from, to in
            try await db.from("top_list_items").select("work_id").eq("top_list_id", value: list).order("work_id").range(from: from, to: to).execute().value
        }
        let gone = held.map(\.work_id).filter { !seen.contains($0) }
        for start in stride(from: 0, to: gone.count, by: 80) {
            try await db.from("top_list_items").delete().eq("top_list_id", value: list)
                .in("work_id", values: Array(gone[start..<min(start + 80, gone.count)])).execute()
        }
        return list
    }

    /// the database gives a thousand rows at a time: this asks until there are no more
    static func pages<T: Sendable>(upTo most: Int = .max, _ get: @Sendable (_ from: Int, _ to: Int) async throws -> [T]) async throws -> [T] {
        var out: [T] = []
        while true {
            let page = try await get(out.count, out.count + 999)
            out += page
            if page.count < 1000 || out.count >= most { return out }
        }
    }

    public func arrangeUpNext(listId: String, order: [String]) async throws {
        // all in one go, so it's the whole new order or the old one, never half of each
        struct Row: Encodable { var list_id: String; var work_id: String; var position: Int }
        guard !order.isEmpty else { return }
        try await client.from("list_items")
            .upsert(order.enumerated().map { Row(list_id: listId, work_id: $1, position: $0) }, onConflict: "list_id,work_id").execute()
    }

    public func savePush(token: String) async throws {
        try await client.rpc("push_save", params: ["p_endpoint": "apns:" + token, "p_p256dh": "-", "p_auth": "-"]).execute()
    }

    public func tell(_ n: Ping) async {
        guard let body = try? JSONEncoder().encode(n) else { return }
        await push(body)
    }

    /// to the worker, as you
    private func push(_ body: Data?) async {
        guard let token = try? await client.auth.session.accessToken else { return }
        var req = WorkerClient().request(WorkerClient.defaultBase.appendingPathComponent("push/send"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.httpBody = body
        _ = try? await URLSession.shared.data(for: req)
    }

    public func dropPush(token: String) async throws {
        try await client.from("push_subs").delete().eq("endpoint", value: "apns:" + token).execute()
    }

    // MARK: rooms

    public func createRoom(name: String) async throws -> Room {
        if let p = Self.roomProblem(name) { throw RoomsError.message(p) }
        return try await client.rpc("create_room", params: ["p_name": name.trimmingCharacters(in: .whitespacesAndNewlines)]).execute().value
    }

    public func joinRoom(code: String) async throws -> Room {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty else { throw RoomsError.message("Put the code in first.") }
        // a code that matches nothing comes back empty (so the try is counted), not as an error
        struct Maybe: Decodable { var id: String?; var name: String?; var code: String?; var created_by: String? }
        let m: Maybe? = try await client.rpc("join_room", params: ["p_code": c]).execute().value
        guard let m, let id = m.id else { throw RoomsError.message("No room has that code.") }
        return Room(id: id, name: m.name ?? "", code: m.code, createdBy: m.created_by)
    }

    public func setRoomSymbol(_ roomId: String, symbol: String) async throws {
        try await client.rpc("set_room_symbol", params: ["p_room": roomId, "p_symbol": symbol]).execute()
    }

    public func roomWants(_ roomId: String) async throws -> RoomWants {
        try await client.rpc("room_wants", params: ["p_room": roomId]).execute().value
    }

    public func setShareNext(_ roomId: String, on: Bool) async throws {
        struct P: Encodable { var p_room: String; var p_on: Bool }
        try await client.rpc("set_share_next", params: P(p_room: roomId, p_on: on)).execute()
    }

    public func renameRoom(_ roomId: String, name: String) async throws -> Room {
        if let p = Self.roomProblem(name) { throw RoomsError.message(p) }
        return try await client.rpc("rename_room", params: ["p_room": roomId, "p_name": name.trimmingCharacters(in: .whitespacesAndNewlines)]).execute().value
    }

    public func removeMember(_ roomId: String, userId: String) async throws {
        try await client.rpc("room_remove_member", params: ["p_room": roomId, "p_user": userId]).execute()
    }

    public func newRoomCode(_ roomId: String) async throws -> Room {
        try await client.rpc("room_new_code", params: ["p_room": roomId]).execute().value
    }

    public func peekRoom(code: String) async -> RoomPeek? {
        let rows: [RoomPeek]? = try? await client.rpc("peek_room", params: ["p_code": code]).execute().value
        return rows?.first
    }

    public func personId(handle: String) async -> String? {
        struct Holder: Decodable { var owner: String }
        let rows: [Holder]? = try? await client.from("handles").select("owner").eq("handle", value: handle.lowercased()).limit(1).execute().value
        return rows?.first?.owner
    }

    public func leaveRoom(_ roomId: String) async throws {
        try await client.rpc("leave_room", params: ["p_room_id": roomId]).execute()
    }

    public func findPeople(_ query: String) async throws -> [Profile] {
        let t = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard t.count >= 2 else { return [] }
        struct Args: Encodable { var p_q: String; var p_limit: Int }
        return try await client.rpc("find_people", params: Args(p_q: t, p_limit: 20)).execute().value
    }

    // MARK: You and other people

    public func updateProfile(userId: String, handle: String, bio: String?, avatar: Avatar?) async throws -> Profile {
        let h = handle.lowercased().trimmingCharacters(in: .whitespaces)
        if let p = NameFilter.handleProblem(h) { throw RoomsError.message(p) }
        if let b = bio, let p = People.bioProblem(b) { throw RoomsError.message(p) }
        guard let was = try await profile(id: userId) else { throw RoomsError.message("Couldn't find you. Try again.") }
        if h != was.handle.lowercased() {
            struct Holder: Decodable { var owner: String }
            let held: [Holder] = (try? await client.from("handles").select("owner").eq("handle", value: h).limit(1).execute().value) ?? []
            if let o = held.first?.owner, o.lowercased() != userId.lowercased() { throw RoomsError.message("Someone already has that one.") }
            try await client.rpc("claim_handle", params: ["want": h]).execute()
        }
        struct Row: Encodable { var bio: String?; var avatar: Avatar?
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: K.self)
                try c.encode(bio, forKey: .bio)  // null clears it
                if let avatar { try c.encode(avatar, forKey: .avatar) }
            }
            enum K: String, CodingKey { case bio, avatar }
        }
        let b = bio?.trimmingCharacters(in: .whitespacesAndNewlines)
        try await client.from("profiles").update(Row(bio: b?.isEmpty == false ? b : nil, avatar: avatar)).eq("id", value: userId).execute()
        guard let me = try await profile(id: userId) else { throw RoomsError.message("Couldn't save that. Try again.") }
        return me
    }

    public func profilePage(id: String) async throws -> ProfilePage {
        guard let p = try await profile(id: id) else { throw RoomsError.message("Couldn't find them.") }
        async let es: [Entry] = client.from("entries").select(Self.entrySelect).eq("user_id", value: id).eq("part", value: false)
            .order("created_at", ascending: false).limit(200).execute().value
        async let all = client.from("entries").select("id", head: true, count: .exact).eq("user_id", value: id).eq("part", value: false)
            .is("context->before", value: nil).execute().count
        async let ls: [ThemeList] = client.from("theme_lists").select("*").eq("owner", value: id).order("updated_at", ascending: false).limit(30).execute().value
        async let tops: [TopList] = client.from("top_lists").select("id,owner,name").eq("owner", value: id).eq("name", value: "all time").limit(1).execute().value
        var page = ProfilePage(profile: p, entries: (try? await es) ?? [], lists: (try? await ls) ?? [])
        page.total = try? await all
        if !page.lists.isEmpty {
            page.listItems = (try? await client.from("theme_list_items").select("*").in("list_id", values: page.lists.map(\.id)).execute().value) ?? []
        }
        if let t = (try? await tops)?.first {
            let items: [TopListItem] = (try? await client.from("top_list_items").select("top_list_id,work_id,rank").eq("top_list_id", value: t.id).order("rank").execute().value) ?? []
            page.four = items.map(\.workId)
        }
        page.entries = page.entries.filter { $0.context?["before"]?.bool != true }
        return page
    }

    public func setFollow(_ id: String, on: Bool, userId: String) async throws {
        if on { try await client.from("follows").upsert(Follow(follower: userId, followee: id), onConflict: "follower,followee", ignoreDuplicates: true).execute() }
        else { try await client.from("follows").delete().eq("follower", value: userId).eq("followee", value: id).execute() }
    }

    public func block(_ id: String, userId: String) async throws {
        try await client.rpc("block_them", params: ["target": id]).execute()
    }

    public func unblock(_ id: String, userId: String) async throws {
        try await client.from("blocks").delete().eq("blocker", value: userId).eq("blocked", value: id).execute()
    }

    public func blocked(userId: String) async throws -> [Profile] {
        struct Row: Decodable { var blocked: String }
        let rows: [Row] = try await client.from("blocks").select("blocked").eq("blocker", value: userId).execute().value
        guard !rows.isEmpty else { return [] }
        return try await client.from("profiles").select("id,handle,bio,avatar").in("id", values: rows.map(\.blocked)).execute().value
    }

    public func report(user id: String, entry: String?, list: String?, reason: String, note: String?, userId: String) async throws {
        struct Row: Encodable { var reporter: String; var about_user: String; var about_entry: String?; var about_list: String?; var reason: String; var note: String? }
        try await client.from("reports").insert(Row(reporter: userId, about_user: id, about_entry: entry, about_list: list, reason: reason, note: note)).execute()
    }

    public func everyone(userId: String) async throws -> [Entry] {
        try await client.from("entries").select(Self.entrySelect).neq("user_id", value: userId).eq("room_only", value: false)
            .is("context->imported", value: nil).order("created_at", ascending: false).limit(150).execute().value
    }

    public func older(than before: String, by people: [String], limit: Int) async throws -> [Entry] {
        guard !people.isEmpty else { return [] }
        return try await client.from("entries").select(Self.entrySelect).in("user_id", values: people)
            .is("context->imported", value: nil)
            // a plus in a query string can arrive as a space
            .lt("created_at", value: before.replacingOccurrences(of: "+00:00", with: "Z"))
            .order("created_at", ascending: false).limit(limit).execute().value
    }

    public func month(of people: [String], since: String) async throws -> [Entry] {
        guard !people.isEmpty else { return [] }
        let db = client
        async let whole: [Entry] = db.from("entries").select(Self.entrySelect).in("user_id", values: people)
            .eq("private", value: false).gte("rated_on", value: since).order("rated_on", ascending: false).limit(1000).execute().value
        // a show falls off against its best season, which can be from any time
        async let parts: [Entry] = db.from("entries").select(Self.tasteSelect).in("user_id", values: people)
            .eq("private", value: false).eq("part", value: true).order("rated_on", ascending: false).limit(1000).execute().value
        return try await whole + parts
    }

    public func deleteMe() async throws {
        try await client.rpc("delete_me").execute()
    }

    public func openMyLogs() async throws -> Int { try await client.rpc("open_my_logs").execute().value }

    public func exportMe() async throws -> Data {
        try Export.pretty(try await client.rpc("export_me").execute().data)
    }

    public func newList(title: String, first: String?, userId: String) async throws -> ThemeList {
        if let p = Self.listProblem(title) { throw RoomsError.message(p) }
        struct Row: Encodable { var owner: String; var title: String; var note: String?; var ranked = true; var open = false }
        let l: ThemeList = try await client.from("theme_lists")
            .insert(Row(owner: userId, title: title.trimmingCharacters(in: .whitespacesAndNewlines), note: nil)).select().single().execute().value
        if let first { try await addToList(l.id, workId: first, userId: userId, position: 0) }
        return l
    }

    public func addToList(_ listId: String, workId: String, userId: String, position: Int) async throws {
        try await client.from("theme_list_items")
            .upsert(ThemeListItem(listId: listId, workId: workId, addedBy: userId, position: position), onConflict: "list_id,work_id", ignoreDuplicates: true).execute()
    }

    public func removeFromList(_ listId: String, workId: String) async throws {
        try await client.from("theme_list_items").delete().eq("list_id", value: listId).eq("work_id", value: workId).execute()
    }

    public func updateList(_ list: ThemeList) async throws {
        /// a line or an end date taken off has to be sent as null, not left out
        struct Row: Encodable {
            var l: ThemeList
            enum Key: String, CodingKey { case title, note, ranked, open, due, updated_at }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(l.title, forKey: .title)
                try c.encode(l.note, forKey: .note)
                try c.encode(l.ranked, forKey: .ranked)
                try c.encode(l.open, forKey: .open)
                try c.encode(l.due, forKey: .due)
                try c.encode(Stamp.now(), forKey: .updated_at)
            }
        }
        try await client.from("theme_lists").update(Row(l: list)).eq("id", value: list.id).execute()
    }

    public func moveOnList(_ listId: String, to positions: [String: Int]) async throws {
        let db = client
        try await withThrowingTaskGroup(of: Void.self) { g in
            for (work, at) in positions {
                g.addTask {
                    _ = try await db.from("theme_list_items").update(["position": at]).eq("list_id", value: listId).eq("work_id", value: work).execute()
                }
            }
            try await g.waitForAll()
        }
    }

    public func deleteList(_ listId: String) async throws {
        // what's on it, its likes and saves go with it (on delete cascade)
        try await client.from("theme_lists").delete().eq("id", value: listId).execute()
    }

    public func runs(ids: [String]) async throws -> RunsFound {
        guard !ids.isEmpty else { return RunsFound() }
        return try await filled(client.from("theme_lists").select("*").in("id", values: ids).execute().value)
    }

    public func findRuns(_ query: String) async throws -> RunsFound {
        let q = query.filter { !"%_*\\".contains($0) }.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return RunsFound() }
        return try await filled(client.from("theme_lists").select("*").ilike("title", pattern: "%\(q)%")
            .order("updated_at", ascending: false).limit(20).execute().value)
    }

    /// runs with everything their rows and pages show
    private func filled(_ lists: [ThemeList]) async throws -> RunsFound {
        guard !lists.isEmpty else { return RunsFound() }
        let db = client, ids = lists.map(\.id), owners = Array(Set(lists.map(\.owner)))
        async let likes: [ThemeListLike] = db.from("theme_list_likes").select("list_id,user_id").in("list_id", values: ids).execute().value
        async let people: [Profile] = db.from("profiles").select("id,handle,bio,avatar").in("id", values: owners).execute().value
        let items = try await Self.runItems(db, ids)
        let workIds = Array(Set(items.map(\.workId)))
        let works: [Work] = try await Self.works(db, workIds)
        return RunsFound(lists: lists, items: items, likes: (try? await likes) ?? [], works: works, people: (try? await people) ?? [])
    }

    /// titles by id, eighty at a time: any more and the address gets too long to send
    static func works(_ db: SupabaseClient, _ ids: [String]) async throws -> [Work] {
        var out: [Work] = []
        for start in stride(from: 0, to: ids.count, by: 80) {
            out += try await db.from("works").select("*").in("id", values: Array(ids[start..<min(start + 80, ids.count)])).execute().value as [Work]
        }
        return out
    }

    /// everything on these runs, a thousand rows at a time: one answer never holds more, and
    /// the rest used to go missing without a word
    static func runItems(_ db: SupabaseClient, _ ids: [String]) async throws -> [ThemeListItem] {
        var out: [ThemeListItem] = []
        for start in stride(from: 0, to: ids.count, by: 80) {
            let some = Array(ids[start..<min(start + 80, ids.count)])
            var from = 0
            while true {
                let page: [ThemeListItem] = try await db.from("theme_list_items").select("list_id,work_id,added_by,position,added_at")
                    .in("list_id", values: some).order("list_id").order("work_id").range(from: from, to: from + 999).execute().value
                out += page
                if page.count < 1000 { break }
                from += 1000
            }
        }
        return out
    }

    public func likeList(_ listId: String, on: Bool, userId: String) async throws {
        if on { try await client.from("theme_list_likes").upsert(ThemeListLike(listId: listId, userId: userId), onConflict: "list_id,user_id", ignoreDuplicates: true).execute() }
        else { try await client.from("theme_list_likes").delete().eq("list_id", value: listId).eq("user_id", value: userId).execute() }
    }

    public func saveList(_ listId: String, on: Bool, userId: String) async throws {
        struct Row: Encodable { var list_id: String; var user_id: String }
        if on { try await client.from("theme_list_saves").upsert(Row(list_id: listId, user_id: userId), onConflict: "list_id,user_id", ignoreDuplicates: true).execute() }
        else { try await client.from("theme_list_saves").delete().eq("list_id", value: listId).eq("user_id", value: userId).execute() }
    }
}

extension SupabaseService {
    public func aiKeys() async throws -> [AIKey] {
        try await client.from("ai_keys").select("id,label,can_read,created_at,last_used_at").eq("revoked", value: false)
            .order("created_at", ascending: false).execute().value
    }

    public func makeAIKey(label: String, canRead: Bool) async throws -> String {
        struct P: Encodable { var p_label: String; var p_read: Bool }
        let k: String = try await client.rpc("create_ai_key", params: P(p_label: label, p_read: canRead)).execute().value
        return k
    }

    public func revokeAIKey(_ id: String) async throws {
        try await client.rpc("revoke_ai_key", params: ["p_id": id]).execute()
    }

    public func aiPicks() async throws -> [AIPick] {
        try await client.from("ai_picks").select("*").eq("status", value: "waiting").order("created_at").limit(30).execute().value
    }

    public func decideAIPick(_ id: String, taken: Bool) async throws {
        struct P: Encodable { var p_id: String; var p_taken: Bool }
        try await client.rpc("decide_ai_pick", params: P(p_id: id, p_taken: taken)).execute()
    }

    static func items(_ db: SupabaseClient, of list: UserList?) async throws -> [ListItem] {
        guard let list else { return [] }
        return try await pages { from, to in
            try await db.from("list_items").select("*,works(*)").eq("list_id", value: list.id)
                .order("added_at", ascending: false).order("work_id").range(from: from, to: to).execute().value
        }
    }
}

#if os(Linux)
final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
    private var store: [String: Data] = [:]
    private let lock = NSLock()
    func store(key: String, value: Data) throws { lock.lock(); store[key] = value; lock.unlock() }
    func retrieve(key: String) throws -> Data? { lock.lock(); defer { lock.unlock() }; return store[key] }
    func remove(key: String) throws { lock.lock(); store[key] = nil; lock.unlock() }
}
#endif

extension Snapshot {
    /// gather the works and profiles embedded in entries, nows and list items into the lookups
    mutating func collect() {
        for e in mine + feed {
            if let w = e.work { works[w.id] = w }
            if let p = e.profile, p.id != me.id { people[p.id] = p }
            for r in e.replies ?? [] { if let p = r.profile, p.id != me.id, people[p.id] == nil { people[p.id] = p } }
        }
        for n in nows { if let w = n.work { works[w.id] = w } }
        for i in upNext { if let w = i.work { works[w.id] = w } }
    }
}

extension RoomsError {
    /// did the server turn this down for good (bad data, not allowed), rather than fall over
    /// or time out? Only then is a waiting log let go: a 5xx or an expired sign-in tries again.
    public static func refused(_ e: Error) -> Bool {
        if case .message = e as? RoomsError { return true }
        if let p = e as? PostgrestError, let c = p.code {
            if c.hasPrefix("PGRST3") { return false }            // sign-in trouble: fixed by signing in again
            return ["22", "23", "42", "P0"].contains(String(c.prefix(2))) || c.hasPrefix("PGRST1") || c.hasPrefix("PGRST2")
        }
        if let h = e as? HTTPError {
            let s = h.response.statusCode
            return (400..<500).contains(s) && ![401, 403, 408, 429].contains(s)
        }
        return false
    }
}

