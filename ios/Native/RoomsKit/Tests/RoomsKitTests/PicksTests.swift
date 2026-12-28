import XCTest
@testable import RoomsKit

private func demo() throws -> DemoService {
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
    return try DemoService(json: Data(contentsOf: u))
}

final class PicksTests: XCTestCase {
    func testRoomPicksMatchIndexHTML() throws {
        let s = try demo().data.snapshot()
        let ours = Picks.room(s, roomId: "r1", today: Stamp.today())
        XCTAssertEqual(ours.map(\.work.id), Reference.roomPicks.map(\.work))
        for (a, b) in zip(ours, Reference.roomPicks) {
            XCTAssertEqual(a.group, b.group, accuracy: 0.0001, a.work.id)
            XCTAssertEqual(a.mine == nil, b.mine == nil, a.work.id)
            if let m = a.mine, let r = b.mine { XCTAssertEqual(m, r, accuracy: 0.0001, a.work.id) }
            XCTAssertEqual(a.fans.sorted(), b.fans.sorted(), a.work.id)
            XCTAssertEqual(a.unseen, b.unseen, a.work.id)
        }
    }

    func testGivingUpCountsAsTwoStarsAtMost() {
        var e = Entry(id: "1", userId: "a", workId: "film:1", ratedOn: "2026-12-01", score: 9)
        XCTAssertEqual(e.tasteScore, 9)
        e.context = .object(["done": .string("Didn't finish")])
        XCTAssertTrue(e.gaveUp); XCTAssertEqual(e.tasteScore, 4)
    }

    func testCorrPullsTowardsALittleAlike() {
        XCTAssertEqual(Taste.corr([:], meanA: 7, [:], meanB: 7), 0.15, accuracy: 1e-9)
        let a = ["x": 10, "y": 2], b = ["x": 9, "y": 3]
        XCTAssertEqual(Taste.corr(a, meanA: 6, b, meanB: 6), 2.0 / 8 * 1 + 6.0 / 8 * 0.15, accuracy: 1e-9)
    }

    func testHomePicks() throws {
        let s = try demo().data.snapshot()
        let top = Picks.home(s, today: Stamp.today())
        XCTAssertFalse(top.isEmpty)
        XCTAssertLessThanOrEqual(top.count, 4)
        for p in top {
            XCTAssertFalse(s.logged(p.work.id)); XCTAssertNil(s.myNow(p.work.id))
            XCTAssertGreaterThanOrEqual(p.mine ?? 0, 6)
        }
        XCTAssertEqual(top.first?.work.id, "film:30")
        let c = try XCTUnwrap(top.first?.closest(me: s.me.id))
        XCTAssertTrue(["u-mo", "u-cass"].contains(c.id))
        XCTAssertEqual(top.first?.likely, "4½★")
    }

    /// a room of five, "a" to "d" and you
    private func five(_ entries: [(String, String, Int)]) -> Snapshot {
        var works: [String: Work] = [:]
        for e in entries { works[e.1] = Work(id: e.1, kind: .film, title: e.1) }
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: works)
        s.rooms = [Room(id: "r", name: "R", code: nil, createdBy: nil)]
        s.roomMembers = ["me", "a", "b", "c", "d"].map { RoomMember(roomId: "r", userId: $0, joinedAt: nil) }
        let es = entries.enumerated().map { i, e in Entry(id: "e\(i)", userId: e.0, workId: e.1, ratedOn: "2026-12-01", score: e.2) }
        s.taste = es
        s.mine = es.filter { $0.userId == "me" }
        return s
    }

    func testForYouSaysWhatNearlyEveryoneLoved() {
        let s = five([("a", "film:1", 10), ("b", "film:1", 9), ("c", "film:1", 9), ("d", "film:1", 9), ("me", "film:9", 8)])
        // not for the room, most of which has seen it
        XCTAssertFalse(Picks.room(s, roomId: "r", today: "2026-12-20").contains { $0.work.id == "film:1" })
        XCTAssertEqual(Picks.home(s, today: "2026-12-20").map(\.work.id), ["film:1"])
    }

    func testForYouIsntEmptiedByWhatYouveLogged() {
        var es: [(String, String, Int)] = []
        for i in 1...6 { es.append(("a", "film:\(i)", 10)); es.append(("me", "film:\(i)", 10)) }
        es += [("b", "film:7", 8), ("b", "film:8", 5)]
        let s = five(es)
        XCTAssertEqual(Picks.home(s, today: "2026-12-20").map(\.work.id), ["film:7"])
        XCTAssertTrue(Picks.home(s, today: "2026-12-20", without: ["film:7"]).isEmpty)
    }

    func testNoMatchUntilYouShareThree() throws {
        let two = five([("a", "film:1", 9), ("a", "film:2", 8), ("a", "film:3", 6), ("me", "film:2", 8), ("me", "film:3", 6)])
        let c = try XCTUnwrap(Picks.home(two, today: "2026-12-20").first?.closest(me: "me"))
        XCTAssertEqual(c.id, "a"); XCTAssertNil(c.match)
        let three = five([("a", "film:1", 9), ("a", "film:2", 8), ("a", "film:3", 6), ("a", "film:4", 4),
                          ("me", "film:2", 8), ("me", "film:3", 6), ("me", "film:4", 4)])
        XCTAssertNotNil(Picks.home(three, today: "2026-12-20").first?.closest(me: "me")?.match)
    }

    func testRightNowIsTheLastFortnight() {
        func now(_ d: String) -> Now { Now(userId: "a", workId: "film:1", startedOn: "2026-01-01", at: nil, updatedAt: d, work: nil) }
        XCTAssertTrue(now("2026-12-06T10:00:00Z").recent(today: "2026-12-20"))
        XCTAssertFalse(now("2026-12-05T10:00:00Z").recent(today: "2026-12-20"))
    }

    func testListNextPickComesSecond() {
        let s = five([("a", "film:1", 10), ("a", "film:2", 10), ("a", "film:3", 9), ("a", "film:4", 8), ("a", "film:5", 8), ("me", "film:9", 8)])
        func top(_ next: String?) -> [String] {
            let whys = next.map { [$0: ListWhy(listId: "x", text: "Next in X", next: true, rank: 4)] } ?? [:]
            return Picks.home(s, today: "2026-12-20", whys: whys).map(\.work.id)
        }
        XCTAssertEqual(top(nil), ["film:1", "film:2", "film:3", "film:4"])
        XCTAssertEqual(top("film:5"), ["film:1", "film:5", "film:2", "film:3"])   // would have missed out: comes in second
        XCTAssertEqual(top("film:3"), ["film:1", "film:2", "film:3", "film:4"])   // there already: keeps its place
    }

    func testStaleNow() throws {
        let s = try demo().data.snapshot()
        let n = try XCTUnwrap(Stale.now(s, today: Stamp.today()))
        XCTAssertEqual(n.workId, "tv:2")
        XCTAssertNil(Stale.now(s, today: Stamp.today(), snoozed: ["tv:2": Date().addingTimeInterval(-86400)]))
        XCTAssertNil(Stale.now(s, today: Stamp.today(), snoozed: ["tv:2": Date().addingTimeInterval(-6 * 86400)]))
        XCTAssertNotNil(Stale.now(s, today: Stamp.today(), snoozed: ["tv:2": Date().addingTimeInterval(-8 * 86400)]))
        // a show that moved yesterday isn't asked about
        var fresh = s
        fresh.nows = s.nows.map { var n = $0; if n.userId == s.me.id { n.updatedAt = Stamp.now() }; return n }
        XCTAssertNil(Stale.now(fresh, today: Stamp.today()))
    }

    func testListPoolAndRecs() throws {
        let s = try demo().data.snapshot()
        let found = Dictionary(uniqueKeysWithValues: Curated.all.flatMap(\.items).compactMap { it in
            Curated.find(it, among: Array(s.works.values)).map { (it.key, $0) } })
        XCTAssertEqual(found["film|Heat"]?.id, "film:1")
        XCTAssertEqual(found["film|The Thing"]?.id, "film:30")
        let curated = Curated.all.map { $0.card(found: found) }
        let pool = Lists.pool(s, curated: curated)
        XCTAssertEqual(pool.first?.id, "tl3")                     // yours first
        XCTAssertEqual(pool.first?.src, .yours)
        XCTAssertTrue(pool.contains { $0.id == "rooms:heist" && $0.items.count == 2 })
        XCTAssertFalse(pool.contains { $0.id == "rooms:flight" })  // none of it found
        let recs = Lists.recs(s, pool: pool)
        XCTAssertFalse(recs.contains { $0.list.owner == s.me.id })
        XCTAssertTrue(recs.allSatisfy { $0.count >= 3 && $0.seen < $0.count })
        let mo = try XCTUnwrap(recs.first { $0.id == "tl1" })
        XCTAssertTrue(mo.why.hasPrefix("Because you gave "), mo.why)
        XCTAssertEqual(recs.map(\.score), recs.map(\.score).sorted(by: >))
    }

    func testListWhys() throws {
        let s = try demo().data.snapshot()
        let pool = Lists.pool(s)
        let why = Lists.whys(s, pool: pool)
        // tl1 is mo's: you've seen three of its five, so what's left is next
        XCTAssertEqual(why["film:2"]?.next, true)
        XCTAssertTrue(why["film:2"]?.text.hasPrefix("Next in ") == true)
        XCTAssertNil(why["film:1"])   // logged
    }

    func testTheRunYoureClosestToFinishing() throws {
        var s = try demo().data.snapshot()
        let l = try XCTUnwrap(Lists.toFinish(s, pool: Lists.pool(s)))
        let left = { (l: ListCard) in l.items.count - l.seen(s) }
        XCTAssertGreaterThan(left(l), 0)
        for o in Lists.pool(s) where s.friendIds.contains(o.owner) && !o.ended() && o.seen(s) >= 2 && left(o) > 0 {
            XCTAssertLessThanOrEqual(left(l), left(o), o.title)
        }
        XCTAssertFalse(s.logged(try XCTUnwrap(l.next(s))))
        // one that's ended isn't offered, here or in the suggestions
        for i in s.themeLists.indices { s.themeLists[i].due = "2020-01-01" }
        XCTAssertNil(Lists.toFinish(s, pool: Lists.pool(s)))
        XCTAssertTrue(Lists.recs(s, pool: Lists.pool(s)).isEmpty)
    }

    func testEditingARun() async throws {
        let d = try demo(), me = d.data.me.id
        func card() throws -> ListCard {
            let s = d.data.snapshot()
            return ListCard(try XCTUnwrap(s.themeLists.first { $0.id == "tl3" }), in: s)
        }
        XCTAssertEqual(try card().workIds, ["film:1", "tv:1", "book:2", "film:4"])
        // taking one off and adding another puts the new one last, not on top of the old last
        try await d.removeFromList("tl3", workId: "film:1")
        try await d.addToList("tl3", workId: "film:9", userId: me, position: try card().nextPosition)
        XCTAssertEqual(try card().workIds, ["tv:1", "book:2", "film:4", "film:9"])
        XCTAssertEqual(Set(try card().items.map(\.position)).count, 4)
        // a new order moves only what has to
        let order = ["film:9", "tv:1", "book:2", "film:4"]
        let moves = try card().moves(to: order)
        XCTAssertEqual(moves, ["film:9": 0])
        try await d.moveOnList("tl3", to: ["film:9": 0, "tv:1": 1, "book:2": 2, "film:4": 3])
        XCTAssertEqual(try card().workIds, order)
        XCTAssertTrue(try card().moves(to: order).isEmpty)
        var l = try XCTUnwrap(d.data.themeLists.first { $0.id == "tl3" })
        l.title = "Long, and worth it"; l.note = "Set a night aside."; l.open = true; l.due = "2030-01-01"
        try await d.updateList(l)
        let c = try card()
        XCTAssertEqual([c.title, c.note, c.due], ["Long, and worth it", "Set a night aside.", "2030-01-01"])
        XCTAssertTrue(c.open)
        XCTAssertNotNil(DemoService.listNoteProblem(String(repeating: "a", count: 301)))
        try await d.deleteList("tl3")
        XCTAssertFalse(d.data.snapshot().themeLists.contains { $0.id == "tl3" })
        XCTAssertTrue(d.data.snapshot().themeItems.filter { $0.listId == "tl3" }.isEmpty)
    }

    func testRunsFetchedByThemselvesReplaceTheOldCopy() async throws {
        let d = try demo()
        let found = try await d.findRuns("cities")
        XCTAssertEqual(found.lists.map(\.id), ["tl2"])
        var s = d.data.snapshot()
        let n = s.themeLists.count, items = s.themeItems.count
        s.add(found)
        XCTAssertEqual(s.themeLists.count, n)
        XCTAssertEqual(s.themeItems.count, items)
    }

    func testListWrites() async throws {
        let d = try demo()
        let me = d.data.me.id
        await XCTAssertThrowsAsync(try await d.newList(title: "  ", first: nil, userId: me))
        let l = try await d.newList(title: "Two hours or less", first: "film:2", userId: me)
        var s = d.data.snapshot()
        XCTAssertEqual(s.items(of: s.themeLists.first { $0.id == l.id }!).map(\.workId), ["film:2"])
        try await d.likeList("tl1", on: true, userId: me)
        try await d.saveList("tl1", on: true, userId: me)
        s = d.data.snapshot()
        XCTAssertTrue(s.themeLikes.contains { $0.listId == "tl1" && $0.userId == me })
        XCTAssertTrue(s.savedLists.contains("tl1"))
        XCTAssertEqual(Lists.pool(s).first { $0.id == "tl1" }?.src, .yours)
        try await d.removeFromList(l.id, workId: "film:2")
        XCTAssertTrue(d.data.snapshot().themeItems.filter { $0.listId == l.id }.isEmpty)
    }
}

func XCTAssertThrowsAsync<T>(_ f: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async {
    do { _ = try await f(); XCTFail("didn't throw", file: file, line: line) } catch {}
}
