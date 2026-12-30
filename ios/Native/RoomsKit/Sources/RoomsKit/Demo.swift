import Foundation

/// The demo: seeded people, entries and lists (demo.json, written from demo.js by
/// tools/native-gen.mjs), held in memory, no network for data. It's what `-demo` runs and
/// how CI screenshots real screens. Every date in it moves with today, so "three days ago"
/// stays three days ago.
public final class DemoService: RoomsService, @unchecked Sendable {
    private var held: DemoData
    private let lock = NSLock()
    /// what the demo holds now, writes included
    public var data: DemoData { lock.lock(); defer { lock.unlock() }; return held }
    private func change<T>(_ f: (inout DemoData) throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f(&held) }
    public var isDemo: Bool { true }
    /// how long a write pretends to take, so the app's waiting states get seen; 0 in tests
    public var delay: Duration = .zero

    public init(json: Data, today: Date = Date()) throws { held = try DemoData(json: json, today: today) }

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
    public func snapshot(for me: Profile, keeping was: Snapshot?) async throws -> Snapshot { data.snapshot() }

    // MARK: logging, in memory

    public var catalog: Catalog { DemoCatalog(data: data) }

    private func wait() async { if delay > .zero { try? await Task.sleep(for: delay) } }

    public func ensureWork(_ w: Work, parents: [Work]) async throws -> Work {
        await wait()
        return change { d in
            for it in parents + [w] {
                if let i = d.works.firstIndex(where: { $0.id == it.id }) {
                    var keep = it
                    // what the demo already knows about it wins over a bare search hit
                    if keep.credits == nil { keep = d.works[i] }
                    d.works[i] = keep
                } else {
                    var it = it; it.parentId = PartID(it.id)?.parentId; d.works.append(it)
                }
            }
            return d.works.first { $0.id == w.id } ?? w
        }
    }

    public func entries(forWork id: String, by people: [String]) async throws -> [Entry] {
        try await entries(forWork: id).filter { people.contains($0.userId) }
    }
    public func entries(forWork id: String) async throws -> [Entry] {
        let d = data, snap = d.snapshot()
        return d.entries.filter { $0.workId == id }.map { d.dressed($0, works: snap.works, people: snap.people.merging([d.me.id: d.me]) { a, _ in a }) }
            .sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
    }

    public func save(_ draft: EntryDraft, userId: String, editId: String?) async throws -> Entry {
        if let p = draft.problem { throw RoomsError.message(p) }
        await wait()
        let id = change { d -> String in
            let editId = editId ?? draft.id
            var e = Entry(id: editId ?? "e-\(UUID().uuidString.prefix(8).lowercased())", userId: userId, workId: draft.workId, ratedOn: draft.ratedOn, score: draft.score)
            let note = draft.note?.trimmingCharacters(in: .whitespacesAndNewlines)
            e.note = note?.isEmpty == false ? note : nil
            e.loved = draft.loved?.isEmpty == false ? draft.loved : nil
            e.context = draft.context?.isEmpty == false ? .object(draft.context!) : nil
            e.roomOnly = draft.roomOnly
            e.private = draft.isPrivate
            if let i = d.entries.firstIndex(where: { $0.id == editId }) { e.createdAt = d.entries[i].createdAt; d.entries[i] = e }
            else { e.createdAt = Stamp.now(); d.entries.append(e) }
            return e.id
        }
        guard let saved = try await entries(forWork: draft.workId).first(where: { $0.id == id }) else { throw RoomsError.message("Couldn't save that.") }
        return saved
    }

    public func deleteEntry(id: String) async throws {
        await wait()
        change { d in d.entries.removeAll { $0.id == id }; d.reactions.removeAll { $0.entryId == id }; d.replies.removeAll { $0.entryId == id } }
    }

    @discardableResult
    public func setUpNext(_ workId: String, on: Bool, userId: String, listId: String?) async throws -> String {
        await wait()
        return change { d in
            let list: String
            if let l = d.lists.first(where: { $0.owner == userId }) { list = l.id }
            else { list = "L-\(UUID().uuidString.prefix(6))"; d.lists.append(UserList(id: list, owner: userId, name: "the shelf", createdAt: Stamp.now())) }
            d.listItems.removeAll { $0.listId == list && $0.workId == workId }
            if on { d.listItems.append(ListItem(listId: list, workId: workId, addedAt: Stamp.now(), position: nil)) }
            return list
        }
    }

    public func startNow(_ workId: String, at: String?, userId: String, started: Bool) async throws {
        await wait()
        change { d in
            let was = d.nows.first { $0.userId == userId && $0.workId == workId }
            d.nows.removeAll { $0.userId == userId && $0.workId == workId }
            d.nows.append(Now(userId: userId, workId: workId, startedOn: was?.startedOn ?? Stamp.today(), at: at, updatedAt: Stamp.now()))
        }
    }

    public func stopNow(_ workId: String, userId: String) async throws {
        await wait()
        change { d in d.nows.removeAll { $0.userId == userId && $0.workId == workId } }
    }

    public func handOver(_ workId: String, to people: [String], note: String?, userId: String) async throws {
        await wait()
        change { d in
            for p in people where p != userId && !d.handovers.contains(where: { $0.sender == userId && $0.recipient == p && $0.workId == workId }) {
                d.handovers.insert(Handover(id: UUID().uuidString, sender: userId, recipient: p, workId: workId,
                                            note: note?.isEmpty == false ? note : nil, createdAt: Stamp.now()), at: 0)
            }
        }
    }

    public func answerHandover(_ id: String, accepted: Bool) async throws {
        change { d in
            if let i = d.handovers.firstIndex(where: { $0.id == id }) { d.handovers[i].accepted = accepted; d.handovers[i].actedAt = Stamp.now() }
        }
    }

    public func setSeen(_ workId: String, on: Bool, userId: String) async throws {
        change { d in
            d.seen.removeAll { $0.userId == userId && $0.workId == workId }
            if on { d.seen.append(Seen(userId: userId, workId: workId, seenOn: Stamp.today())) }
        }
    }
}

extension DemoService {
    public func react(entryId: String, kind: String?, userId: String) async throws {
        change { d in
            d.reactions.removeAll { $0.entryId == entryId && $0.userId == userId }
            if let kind { d.reactions.append(Reaction(entryId: entryId, userId: userId, kind: kind == "like" ? nil : kind, createdAt: Stamp.now())) }
        }
    }

    public func reply(entryId: String, body: String, userId: String) async throws -> Reply {
        if let p = Self.replyProblem(body) { throw RoomsError.message(p) }
        let me = data.me
        return change { d in
            let r = Reply(id: "r-\(UUID().uuidString.prefix(8).lowercased())", entryId: entryId, userId: userId,
                          body: body.trimmingCharacters(in: .whitespacesAndNewlines), createdAt: Stamp.now(),
                          profile: userId == me.id ? me : d.profiles.first { $0.id == userId })
            d.replies.append(r)
            return r
        }
    }

    public func deleteReply(id: String) async throws {
        change { d in d.replies.removeAll { $0.id == id } }
    }

    // MARK: your AI

    public func aiKeys() async throws -> [AIKey] { data.aiKeys }
    public func makeAIKey(label: String, canRead: Bool) async throws -> String {
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if NameFilter.willNotName(l) { throw RoomsError.message("Give it another name.") }
        await wait()
        let raw = "prk_" + (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased().prefix(48)
        change { $0.aiKeys.insert(AIKey(id: "k-\(UUID().uuidString.prefix(6))", label: l.isEmpty ? "My AI" : String(l.prefix(40)), canRead: canRead, createdAt: Stamp.now()), at: 0) }
        return raw
    }
    public func revokeAIKey(_ id: String) async throws { change { $0.aiKeys.removeAll { $0.id == id } } }
    public func aiPicks() async throws -> [AIPick] { data.aiPicks.filter { $0.status == "waiting" } }
    public func decideAIPick(_ id: String, taken: Bool) async throws {
        change { d in if let i = d.aiPicks.firstIndex(where: { $0.id == id }) { d.aiPicks[i].status = taken ? "taken" : "passed" } }
    }

    public func savePush(token: String) async throws {}
    public func tell(_ n: Ping) async {}

    @discardableResult
    // MARK: rooms

    public func createRoom(name: String) async throws -> Room {
        if let p = Self.roomProblem(name) { throw RoomsError.message(p) }
        return change { d in
            let r = Room(id: "room-\(d.rooms.count + 1)", name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                         code: Self.newCode(), createdBy: d.me.id)
            d.rooms.append(r)
            d.roomMembers.append(RoomMember(roomId: r.id, userId: d.me.id, joinedAt: Stamp.now()))
            return r
        }
    }

    public func joinRoom(code: String) async throws -> Room {
        try change { d in
            guard let r = d.rooms.first(where: { ($0.code ?? "").lowercased() == code.trimmingCharacters(in: .whitespaces).lowercased() }) else {
                throw RoomsError.message("No room has that code.")
            }
            if !d.roomMembers.contains(where: { $0.roomId == r.id && $0.userId == d.me.id }) {
                d.roomMembers.append(RoomMember(roomId: r.id, userId: d.me.id, joinedAt: Stamp.now()))
            }
            return r
        }
    }

    public func peekRoom(code: String) async -> RoomPeek? {
        let d = data
        guard let r = d.rooms.first(where: { $0.code?.uppercased() == code.uppercased() }) else { return nil }
        let ids = d.roomMembers.filter { $0.roomId == r.id }.map(\.userId)
        let handles = ids.compactMap { id in id == d.me.id ? d.me.handle : d.profiles.first { $0.id == id }?.handle }.sorted()
        return RoomPeek(name: r.name, members: ids.count, handles: handles)
    }

    public func personId(handle: String) async -> String? {
        let d = data
        return d.me.handle == handle ? d.me.id : d.profiles.first { $0.handle == handle }?.id
    }

    static func newCode() -> String { String((0..<8).map { _ in "ABCDEFGHJKMNPQRSTUVWXYZ23456789".randomElement()! }) }

    public func setRoomSymbol(_ roomId: String, symbol: String) async throws {
        try change { d in
            guard Symbols.rooms.contains(symbol), let i = d.rooms.firstIndex(where: { $0.id == roomId }) else { return }
            d.rooms[i].symbol = symbol
        }
    }

    /// mo and ali share theirs, and each has a few of what you have
    public func roomWants(_ roomId: String) async throws -> RoomWants {
        let d = data, s = d.snapshot()
        let mates = ["mo", "ali"].compactMap { h in d.profiles.first { $0.handle == h }?.id }
        guard d.sharesNext.contains(roomId) else { return RoomWants(sharers: mates) }
        let mine = s.upNext.filter { !s.logged($0.workId) && s.myNow($0.workId) == nil && ($0.work?.release ?? "") <= Stamp.today() }
        let wants = mine.prefix(4).enumerated().map { i, it in
            RoomWants.Want(workId: it.workId, who: (i % 2 == 0 ? mates : [mates[i / 2 % mates.count]]) + [d.me.id], work: it.work)
        }
        return RoomWants(on: true, sharers: mates + [d.me.id], wants: wants.sorted { $0.who.count > $1.who.count })
    }

    public func setShareNext(_ roomId: String, on: Bool) async throws {
        change { d in if on { d.sharesNext.insert(roomId) } else { d.sharesNext.remove(roomId) } }
    }

    public func renameRoom(_ roomId: String, name: String) async throws -> Room {
        if let p = Self.roomProblem(name) { throw RoomsError.message(p) }
        return try change { d in
            guard let i = d.rooms.firstIndex(where: { $0.id == roomId }) else { throw RoomsError.message("That room has gone.") }
            d.rooms[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return d.rooms[i]
        }
    }

    public func removeMember(_ roomId: String, userId: String) async throws {
        try change { d in
            if userId == d.me.id { throw RoomsError.message("Leave the room instead.") }
            d.roomMembers.removeAll { $0.roomId == roomId && $0.userId == userId }
        }
    }

    public func newRoomCode(_ roomId: String) async throws -> Room {
        try change { d in
            guard let i = d.rooms.firstIndex(where: { $0.id == roomId }) else { throw RoomsError.message("That room has gone.") }
            d.rooms[i].code = Self.newCode()
            return d.rooms[i]
        }
    }

    public func leaveRoom(_ roomId: String) async throws {
        change { d in
            d.roomMembers.removeAll { $0.roomId == roomId && $0.userId == d.me.id }
            if !d.roomMembers.contains(where: { $0.roomId == roomId }) { d.rooms.removeAll { $0.id == roomId } }
        }
    }

    public func findPeople(_ query: String) async throws -> [Profile] {
        let t = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "").lowercased()
        guard t.count >= 2 else { return [] }
        let d = data
        return d.profiles.filter { $0.id != d.me.id && !d.blocks.contains($0.id) }
            .compactMap { p -> (Profile, Int)? in
                let h = p.handle.lowercased()
                if h == t { return (p, 0) }
                if h.hasPrefix(t) { return (p, 10 + h.count - t.count) }
                if let r = h.range(of: t) { return (p, 30 + h.distance(from: h.startIndex, to: r.lowerBound)) }
                return nil
            }
            .sorted { ($0.1, $0.0.handle) < ($1.1, $1.0.handle) }.prefix(20).map(\.0)
    }

    // MARK: You and other people

    public func updateProfile(userId: String, handle: String, bio: String?, avatar: Avatar?) async throws -> Profile {
        let h = handle.lowercased().trimmingCharacters(in: .whitespaces)
        if let p = NameFilter.handleProblem(h) { throw RoomsError.message(p) }
        if let b = bio, let p = People.bioProblem(b) { throw RoomsError.message(p) }
        return try change { d in
            if d.profiles.contains(where: { $0.handle.lowercased() == h && $0.id != userId }) { throw RoomsError.message("Someone already has that one.") }
            d.me.handle = h
            let b = bio?.trimmingCharacters(in: .whitespacesAndNewlines)
            d.me.bio = b?.isEmpty == false ? b : nil
            if let avatar { d.me.avatar = avatar }
            return d.me
        }
    }

    public func profilePage(id: String) async throws -> ProfilePage {
        let d = data
        guard let p = id == d.me.id ? d.me : d.profiles.first(where: { $0.id == id }) else { throw RoomsError.message("Couldn't find them.") }
        let s = d.snapshot()
        let es = (id == d.me.id ? s.mine : s.feed.filter { $0.userId == id }).filter { !PartID.isPart($0.workId) && $0.context?["before"]?.bool != true }
        let ls = d.themeLists.filter { $0.owner == id }
        let four = d.topLists.first { $0.owner == id && $0.name == "all time" }.map { t in
            d.topListItems.filter { $0.topListId == t.id }.sorted { $0.rank < $1.rank }.map(\.workId) } ?? []
        return ProfilePage(profile: p, entries: es, lists: ls, listItems: d.themeListItems.filter { i in ls.contains { $0.id == i.listId } }, four: four)
    }

    public func setFollow(_ id: String, on: Bool, userId: String) async throws {
        change { d in
            d.follows.removeAll { $0.follower == userId && $0.followee == id }
            if on { d.follows.append(Follow(follower: userId, followee: id)) }
        }
    }

    public func block(_ id: String, userId: String) async throws {
        change { d in
            if !d.blocks.contains(id) { d.blocks.append(id) }
            d.follows.removeAll { ($0.follower == userId && $0.followee == id) || ($0.follower == id && $0.followee == userId) }
        }
    }

    public func unblock(_ id: String, userId: String) async throws { change { d in d.blocks.removeAll { $0 == id } } }

    public func blocked(userId: String) async throws -> [Profile] {
        let d = data
        return d.blocks.compactMap { b in d.profiles.first { $0.id == b } }
    }

    public func report(user id: String, entry: String?, list: String?, reason: String, note: String?, userId: String) async throws {}
    public func deleteMe() async throws {}
    public func openMyLogs() async throws -> Int {
        let ids = Set(Feed.forRooms(data.snapshot()).map(\.id))
        change { d in for i in d.entries.indices where ids.contains(d.entries[i].id) { d.entries[i].roomOnly = false } }
        return ids.count
    }
    public func exportMe() async throws -> Data { try Export.pretty(Data(#"{"profile":{"handle":"jord"},"entries":[]}"#.utf8)) }
    public func everyone(userId: String) async throws -> [Entry] {
        data.snapshot().feed.filter { $0.userId != userId && $0.roomOnly != true }
    }
    public func older(than before: String, by people: [String], limit: Int) async throws -> [Entry] { [] }
    public func month(of people: [String], since: String) async throws -> [Entry] {
        data.snapshot().feed.filter { people.contains($0.userId) }
    }
    public func dropPush(token: String) async throws {}

    public func saveRank(_ kind: Kind, items: [String], userId: String, listId: String?) async throws -> String {
        change { d in
            let id = listId ?? d.topLists.first { $0.owner == userId && $0.name == Rank.listName(kind) }?.id ?? "rank-\(kind.rawValue)"
            if !d.topLists.contains(where: { $0.id == id }) { d.topLists.append(TopList(id: id, owner: userId, name: Rank.listName(kind))) }
            d.topListItems.removeAll { $0.topListId == id }
            d.topListItems += items.enumerated().map { TopListItem(topListId: id, workId: $1, rank: $0 + 1) }
            return id
        }
    }

    public func arrangeUpNext(listId: String, order: [String]) async throws {
        change { d in
            for (i, w) in order.enumerated() {
                if let j = d.listItems.firstIndex(where: { $0.listId == listId && $0.workId == w }) { d.listItems[j].position = i }
            }
        }
    }

    // MARK: Lists

    public func newList(title: String, first: String?, userId: String) async throws -> ThemeList {
        if let p = Self.listProblem(title) { throw RoomsError.message(p) }
        await wait()
        let l = ThemeList(id: "tl-\(UUID().uuidString.prefix(8).lowercased())", owner: userId,
                          title: title.trimmingCharacters(in: .whitespacesAndNewlines), ranked: true, createdAt: Stamp.now(), updatedAt: Stamp.now())
        change { d in d.themeLists.append(l) }
        if let first { try await addToList(l.id, workId: first, userId: userId, position: 0) }
        return l
    }

    public func addToList(_ listId: String, workId: String, userId: String, position: Int) async throws {
        change { d in
            guard !d.themeListItems.contains(where: { $0.listId == listId && $0.workId == workId }) else { return }
            d.themeListItems.append(ThemeListItem(listId: listId, workId: workId, addedBy: userId, position: position, addedAt: Stamp.now()))
            if let i = d.themeLists.firstIndex(where: { $0.id == listId }) { d.themeLists[i].updatedAt = Stamp.now() }
        }
    }

    public func removeFromList(_ listId: String, workId: String) async throws {
        change { d in d.themeListItems.removeAll { $0.listId == listId && $0.workId == workId } }
    }

    public func updateList(_ list: ThemeList) async throws {
        await wait()
        change { d in
            guard let i = d.themeLists.firstIndex(where: { $0.id == list.id }) else { return }
            d.themeLists[i] = list
            d.themeLists[i].updatedAt = Stamp.now()
        }
    }

    public func moveOnList(_ listId: String, to positions: [String: Int]) async throws {
        change { d in
            for i in d.themeListItems.indices where d.themeListItems[i].listId == listId {
                if let p = positions[d.themeListItems[i].workId] { d.themeListItems[i].position = p }
            }
        }
    }

    public func deleteList(_ listId: String) async throws {
        change { d in
            d.themeLists.removeAll { $0.id == listId }
            d.themeListItems.removeAll { $0.listId == listId }
            d.themeListLikes.removeAll { $0.listId == listId }
            d.themeListSaves.removeAll { $0.listId == listId }
        }
    }

    public func runs(ids: [String]) async throws -> RunsFound {
        let d = data
        return RunsFound(lists: d.themeLists.filter { ids.contains($0.id) }, items: d.themeListItems.filter { ids.contains($0.listId) },
                         likes: d.themeListLikes.filter { ids.contains($0.listId) })
    }

    public func findRuns(_ query: String) async throws -> RunsFound {
        try await runs(ids: data.themeLists.filter { $0.title.localizedCaseInsensitiveContains(query) }.map(\.id))
    }

    public func likeList(_ listId: String, on: Bool, userId: String) async throws {
        change { d in
            d.themeListLikes.removeAll { $0.listId == listId && $0.userId == userId }
            if on { d.themeListLikes.append(ThemeListLike(listId: listId, userId: userId)) }
        }
    }

    public func saveList(_ listId: String, on: Bool, userId: String) async throws {
        change { d in
            d.themeListSaves.removeAll { $0.listId == listId && $0.userId == userId }
            if on { d.themeListSaves.append(ThemeListLike(listId: listId, userId: userId)) }
        }
    }
}

/// The demo's catalog: what demo.json holds, searched by title and by who made it, offline.
public struct DemoCatalog: Catalog {
    public let data: DemoData
    public init(data: DemoData) { self.data = data }

    var whole: [Work] { data.works.filter { !PartID.isPart($0.id) } }

    public func search(_ term: String, kinds: [Kind]) async -> SearchResult {
        let t = term.trimmingCharacters(in: .whitespaces).lowercased()
        guard t.count >= 2 else { return SearchResult() }
        let pool = whole.filter { kinds.contains($0.kind) }
        let hits = pool.filter { $0.title.lowercased().contains(t) }
            .sorted { ($0.title.lowercased() == t ? 0 : 1, $0.title) < ($1.title.lowercased() == t ? 0 : 1, $1.title) }
        // a name typed in full finds what they made, as byPerson does with TMDB
        var person: (label: String, hits: [Work])?
        if t.count >= 3, let who = pool.compactMap(\.creator).first(where: { $0.lowercased().contains(t) }) {
            let theirs = pool.filter { $0.creator == who && !hits.contains($0) }.sorted { ($0.year ?? "") > ($1.year ?? "") }
            if !theirs.isEmpty { person = ("\(theirs[0].kind.creatorLabel) \(who)", theirs) }
        }
        return SearchResult(hits: hits, person: person)
    }

    public func detail(_ hit: Work) async -> Work { data.works.first { $0.id == hit.id } ?? hit }

    /// the demo's: whatever nobody in it has logged, one of each kind in turn
    public func creator(_ name: String, kind: Kind) async -> [Work] {
        Creators.newestFirst(data.works.filter { w in
            !w.isPart && Creators.sameShelf(w.kind, kind) && (w.creator ?? "").components(separatedBy: ", ").contains(name)
        })
    }

    public func best(of year: Int, kind: Kind) async -> [Work]? { whole.filter { $0.kind == kind && $0.year == String(year) } }

    public func popular() async -> [Work] {
        let logged = Set(data.entries.map(\.workId))
        let fresh = whole.filter { !logged.contains($0.id) }
        return Popular.deal(Kind.allCases.map { k in fresh.filter { $0.kind == k } })
    }

    /// anything in the demo that's out
    public func famous() async -> [Work] { whole.filter { !(($0.release ?? "") > Stamp.today()) } }

    /// the demo's own works that aren't out yet
    public func soon(kinds: Set<Kind>) async -> [OutSoon.Item] {
        let today = Stamp.today()
        let until = Stamp.date(today).map { Stamp.dayString($0.addingTimeInterval(Double(OutSoon.days) * 86400)) } ?? today
        let items = whole.compactMap { w -> OutSoon.Item? in
            guard let r = w.release, r > today else { return nil }
            return OutSoon.Item(work: w, date: String(r.prefix(10)), hype: 1)
        }
        return OutSoon.pick(big: [], queues: Kind.allCases.map { k in items.filter { $0.work.kind == k } }, today: today, until: until, kinds: kinds)
    }

    public func seasons(showId: String) async -> [Work] {
        data.works.filter { $0.parentId == showId && PartID($0.id)?.isEpisode == false }.sorted { (PartID($0.id)?.season ?? 0) < (PartID($1.id)?.season ?? 0) }
    }

    public func episodes(seasonId: String) async -> [Work] {
        data.works.filter { $0.parentId == seasonId }.sorted { (PartID($0.id)?.episode ?? 0) < (PartID($1.id)?.episode ?? 0) }
    }

    public func watch(_ w: Work, region: String) async -> WatchOptions? {
        guard let names = data.providers[w.id], !names.isEmpty else { return nil }
        return WatchOptions(region: region, link: nil, included: names.map { .init(name: $0, logo: nil) }, paid: [])
    }

    public func similar(_ w: Work) async -> [Work] {
        let g = Set(w.genres)
        var scored: [(work: Work, n: Int)] = []
        for o in whole where o.kind == w.kind && o.id != w.id {
            let n: Int = Set(o.genres).intersection(g).count + (o.creator == w.creator ? 2 : 0)
            if n > 0 { scored.append((o, n)) }
        }
        scored.sort { $0.n > $1.n }
        return scored.prefix(10).map(\.work)
    }

    /// demo.js keeps a show's episodes on the work (meta.next_ep)
    public func airing(_ w: Work) async -> Airing? {
        let m = data.works.first { $0.id == w.id }?.meta?["next_ep"]
        return Airing.parse(m, last: "last", next: "next", s: "s", e: "e", air: "air")
    }

    public func findSeries(_ w: Work) async throws -> Series? {
        // demo.js keeps a book's series on the work, as the worker's /wd/series would send it
        guard let sr = w.meta?["series"], let name = sr["name"]?.string, let parts = sr["parts"]?.array, parts.count >= 2 else { return nil }
        return Series(name: name, parts: parts.map { p in
            let id = p["id"]?.string
            return .init(id: id, title: p["title"]?.string ?? "", year: p["year"]?.string, cover: id.flatMap { i in data.works.first { $0.id == i }?.cover })
        })
    }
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
    /// lists saved: the same two ids as a like
    public var themeListSaves: [ThemeListLike] = []
    public var follows: [Follow]
    /// who you've blocked
    public var blocks: [String] = []
    /// the rooms that can see your Up next
    public var sharesNext: Set<String> = []
    /// "watch this", both ways
    public var handovers: [Handover] = []
    /// your AI's keys, and what it sent
    public var aiKeys: [AIKey] = []
    public var aiPicks: [AIPick] = []
    /// where things stream: work id → services
    public var providers: [String: [String]]
    /// the demo's own services, and where things streamed the last time the app looked
    public var services: [String] = []
    public var providersBefore: [String: [String]] = [:]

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
        var services: [String]?
        var providersBefore: [String: [String]]?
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
        services = f.services ?? []; providersBefore = f.providersBefore ?? [:]
        // the file keeps no clock on reactions and follows: give them one, so the bell has news
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let made = Dictionary(entries.map { ($0.id, $0.createdAt) }, uniquingKeysWith: { a, _ in a })
        for i in reactions.indices where reactions[i].createdAt == nil {
            let base = made[reactions[i].entryId].flatMap { $0 }.flatMap { Stamp.date($0) } ?? today.addingTimeInterval(-86400)
            reactions[i].createdAt = iso.string(from: min(today.addingTimeInterval(-Double(i + 1) * 1800), base.addingTimeInterval(Double(i + 2) * 3600)))
        }
        // a room you're not in, for an invite link: rue and mo's heist club
        if !rooms.contains(where: { $0.code == "HEIST7" }), let mo = profiles.first(where: { $0.handle == "mo" }),
           let rue0 = profiles.first(where: { $0.handle == "rue" }) {
            rooms.append(Room(id: "r2", name: "Heist Club", code: "HEIST7"))
            roomMembers += [RoomMember(roomId: "r2", userId: rue0.id), RoomMember(roomId: "r2", userId: mo.id)]
        }
        // one waiting in the bell: rue says watch a film you haven't got to
        if let rue = profiles.first(where: { $0.handle == "rue" }),
           let w = works.first(where: { w in
               w.kind == .film && !w.isPart && !entries.contains { $0.userId == me.id && $0.workId == w.id } && !listItems.contains { $0.workId == w.id }
           }) {
            handovers.append(Handover(id: "h1", sender: rue.id, recipient: me.id, workId: w.id, note: "the ending got me",
                                      createdAt: iso.string(from: today.addingTimeInterval(-2 * 3600))))
        }
        // your AI: Grok has a key, and sent a film for Up next and a log to check
        aiKeys = [AIKey(id: "k1", label: "Grok", createdAt: iso.string(from: today.addingTimeInterval(-9 * 86400)),
                        lastUsedAt: iso.string(from: today.addingTimeInterval(-2 * 3600)))]
        let free = works.filter { w in
            w.kind == .film && !w.isPart && w.cover != nil && !entries.contains { $0.userId == me.id && $0.workId == w.id }
                && !listItems.contains { $0.workId == w.id } && !handovers.contains { $0.workId == w.id }
        }
        let logged = Set(entries.filter { $0.userId == me.id }.map(\.workId))
        let liked = entries.filter { $0.userId == me.id && $0.score >= 9 && !PartID.isPart($0.workId) }
            .compactMap { e in works.first { $0.id == e.workId }.map { ($0.title, e.score) } }.first
        if let w = free.first {
            aiPicks.append(AIPick(id: "p1", action: .upNext, kind: .film, title: w.title, year: w.year, workId: w.id,
                                  reason: liked.map { "Because you gave \($0.0) \(Score.stars($0.1))." } ?? "Your kind of slow burn.",
                                  from: "Grok", createdAt: iso.string(from: today.addingTimeInterval(-3 * 3600))))
        }
        if free.count > 1, !logged.contains(free[1].id) {
            let w = free[1]
            aiPicks.append(AIPick(id: "p2", action: .log, kind: .film, title: w.title, year: w.year, workId: w.id, score: 8,
                                  day: Stamp.dayString(today.addingTimeInterval(-86400)), note: "The ending still holds.",
                                  from: "Grok", createdAt: iso.string(from: today.addingTimeInterval(-3600))))
        }
        for i in follows.indices where follows[i].createdAt == nil {
            follows[i].createdAt = iso.string(from: today.addingTimeInterval(-Double(i + 1) * 5 * 3600))
        }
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
        let feed = entries.filter { $0.userId != me.id && !blocks.contains($0.userId) }.map { dressed($0, works: w, people: everyone) }
            .sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
        let upNextId = lists.first { $0.owner == me.id }?.id
        let upNext = listItems.filter { $0.listId == upNextId }.map { i in var i = i; i.work = w[i.workId]; return i }
            .sorted { ($0.addedAt ?? "") > ($1.addedAt ?? "") }
        let nowsDressed = nows.map { n in var n = n; n.work = w[n.workId]; return n }
        var people = everyone; people[me.id] = nil
        let myRoomIds = Set(roomMembers.filter { $0.userId == me.id }.map(\.roomId))
        var snap = Snapshot(me: me, people: people, works: w, mine: mine, feed: feed, nows: nowsDressed, upNext: upNext,
                        themeLists: themeLists.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }, themeItems: themeListItems,
                        themeLikes: themeListLikes, follows: follows, rooms: rooms.filter { myRoomIds.contains($0.id) }, roomMembers: roomMembers.filter { myRoomIds.contains($0.roomId) },
                        topLists: topLists, topItems: topListItems)
        snap.seen = Set(seen.filter { $0.userId == me.id }.map(\.workId))
        snap.upNextListId = upNextId
        snap.followers = follows.filter { $0.followee == me.id && !blocks.contains($0.follower) }
        snap.savedLists = Set(themeListSaves.filter { $0.userId == me.id }.map(\.listId))
        snap.handovers = handovers.filter { $0.sender == me.id || $0.recipient == me.id }.map { h in var h = h; h.work = w[h.workId]; return h }
        snap.isDemo = true
        // For you reads the room's scores: everyone you share a room with, you too
        let roomIds = Set(roomMembers.filter { $0.userId == me.id }.map(\.roomId))
        let inRooms = Set(roomMembers.filter { roomIds.contains($0.roomId) }.map(\.userId))
        snap.taste = (mine + feed).filter { inRooms.contains($0.userId) && !PartID.isPart($0.workId) }
        snap.splitParts()
        return snap
    }
}
