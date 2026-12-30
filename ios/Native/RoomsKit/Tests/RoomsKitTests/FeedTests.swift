import XCTest
@testable import RoomsKit

private func demo() throws -> DemoService {
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
    return try DemoService(json: Data(contentsOf: u))
}

private func e(_ id: String, _ user: String, _ work: String, _ score: Int = 8, note: String? = nil, loved: [String]? = nil, at: String) -> Entry {
    var x = Entry(id: id, userId: user, workId: work, ratedOn: String(at.prefix(10)), score: score, note: note)
    x.loved = loved; x.createdAt = at; x.profile = Profile(id: user, handle: user)
    return x
}

final class FeedTests: XCTestCase {
    func testSearchIdeas() {
        XCTAssertEqual(SearchIdeas.remember("heat", in: ["Heat", "dune"]), ["heat", "dune"])
        XCTAssertEqual(SearchIdeas.remember("a", in: ["dune"]), ["dune"])
        XCTAssertEqual(SearchIdeas.remember("g", in: []).count, 0)
        XCTAssertEqual(SearchIdeas.remember("x7", in: (1...6).map { "t\($0)" }).count, SearchIdeas.keep)
        let es = [
            e("1", "rue", "film:1", at: "2026-12-17T10:00:00Z"),
            e("2", "ali", "film:2", at: "2026-12-16T10:00:00Z"),
            e("3", "rue", "film:2", at: "2026-12-15T10:00:00Z"),
            e("4", "me", "film:3", at: "2026-12-17T11:00:00Z"),
            e("5", "ali", "film:4", at: "2026-12-01T10:00:00Z"),
        ]
        let p = SearchIdeas.thisWeek(es, me: "me", today: "2026-12-18")
        XCTAssertEqual(p.map(\.workId), ["film:2", "film:1"])
        XCTAssertEqual(p.first?.who, ["ali", "rue"])
    }

    func testWhatsNewSinceYouLooked() {
        let es = [
            e("1", "rue", "film:1", note: "Yes.", at: "2026-12-16T10:00:00.120Z"),
            e("2", "me", "film:2", note: "Mine.", at: "2026-12-16T09:30:00Z"),
            e("3", "ali", "film:3", note: "Old.", at: "2026-12-15T09:00:00Z"),
            e("4", "mo", "film:4", note: "Older.", at: "2026-12-14T09:00:00+00:00"),
        ]
        let mark = Feed.when("2026-12-16T00:00:00Z")!
        XCTAssertTrue(Feed.fresh(es, me: "me", since: mark))
        // only your own log is new: no dot
        XCTAssertFalse(Feed.fresh(Array(es.dropFirst()), me: "me", since: mark))
        let rows = Feed.rows(es)
        // rue's is new, yours doesn't count, so the line goes above yours
        XCTAssertEqual(Feed.newLine(rows, me: "me", since: mark), 1)
        // everything seen, or everything new: no line
        XCTAssertNil(Feed.newLine(rows, me: "me", since: Feed.when("2026-12-17T00:00:00Z")!))
        XCTAssertNil(Feed.newLine(Array(rows.prefix(1)), me: "me", since: mark))
        XCTAssertNotNil(Feed.when("2026-12-14T09:00:00+00:00"))
    }

    func testGroupsLinesAndCards() {
        let es = [
            e("1", "rue", "film:1", 10, note: "Yes.", at: "2026-12-16T10:00:00Z"),
            e("2", "ali", "film:9", at: "2026-12-16T09:00:00Z"),
            e("3", "ali", "film:8", at: "2026-12-16T08:00:00Z"),
            e("4", "mo", "film:1", 9, at: "2026-12-15T10:00:00Z"),
            e("5", "rue", "film:1", 4, at: "2026-12-14T10:00:00Z"),   // rue again: one face each
            e("6", "ali", "tv:1:s1e2", at: "2026-12-14T09:00:00Z"),
            e("7", "mo", "tv:1:s1e5", at: "2026-12-14T08:00:00Z"),   // same season as ali's episode
            e("8", "cass", "book:1", loved: ["the world"], at: "2026-12-13T10:00:00Z"),
        ]
        let rows = Feed.rows(es)
        XCTAssertEqual(rows.map(\.id), ["g:film:1", "l:2", "g:tv:1:s1", "c:8"])
        guard case .group(let g) = rows[0], case .line(let run) = rows[1], case .group(let season) = rows[2] else { return XCTFail() }
        XCTAssertEqual(g.entries.map(\.id), ["1", "4"]); XCTAssertEqual(g.names(me: "me"), "rue and mo")
        XCTAssertEqual(g.scoreLine, "avg 5★"); XCTAssertEqual(g.sayings.map(\.id), ["1"])
        XCTAssertEqual(run.map(\.id), ["2", "3"])
        XCTAssertEqual(season.workId, "tv:1")
        // different episodes: each says which, and they don't average
        XCTAssertNil(season.scoreLine)
        XCTAssertEqual(season.given(by: season.entries[0]).bit, "E2")
    }

    func testASeasonIsNotItsLastEpisode() {
        let es = [
            e("1", "ali", "tv:1:s1e3", 2, at: "2026-12-16T10:00:00Z"),
            e("2", "ali", "tv:1:s1e2", 8, note: "Better.", at: "2026-12-15T10:00:00Z"),
            e("3", "mo", "tv:1:s1e5", 10, note: "Wow.", at: "2026-12-14T10:00:00Z"),
            e("4", "mo", "tv:1:s1", 7, at: "2026-12-13T10:00:00Z"),
        ]
        guard case .group(let g) = Feed.rows(es)[0] else { return XCTFail() }
        XCTAssertEqual(g.entries.map(\.id), ["1", "4"])   // mo's score for the season wins over the episode
        XCTAssertEqual(g.given(by: g.entries[0]).score, 5); XCTAssertEqual(g.given(by: g.entries[0]).bit, "2 eps")
        XCTAssertEqual(g.given(by: g.entries[1]).score, 7); XCTAssertNil(g.given(by: g.entries[1]).bit)
        XCTAssertEqual(g.sayings.map(\.id), ["2", "3"])
    }

    private func snap(_ feed: [Entry], whole: Bool) -> Snapshot {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"))
        s.follows = [Follow(follower: "me", followee: "rue"), Follow(follower: "me", followee: "ali")]
        s.roomMembers = ["me", "ali"].map { RoomMember(roomId: "r1", userId: $0) }
        s.feed = feed; s.feedWhole = whole
        return s
    }

    func testImportsAreNotNews() {
        var a = e("1", "rue", "film:1", at: "2026-12-16T10:00:00Z"); a.context = .object(["imported": .bool(true)])
        var b = e("2", "rue", "film:2", at: "2026-12-15T10:00:00Z"); b.context = .object(["before": .bool(true)])
        let c = e("3", "rue", "film:3", at: "2026-12-14T10:00:00Z")
        XCTAssertEqual(Feed.entries(snap([a, b, c], whole: true)).map(\.id), ["3"])
        XCTAssertTrue(Feed.everyone([a, b, c], me: "me").map(\.id) == ["3"])
    }

    func testAFeedNeverHasAGapInIt() {
        let new = e("1", "rue", "film:1", at: "2026-12-16T10:00:00Z"), mid = e("2", "ali", "film:2", at: "2026-12-10T10:00:00Z")
        let old = e("3", "ali", "film:3", at: "2026-12-01T10:00:00Z")
        var s = snap([new, mid], whole: false)
        s.mine = [e("m", "me", "film:9", at: "2026-12-05T10:00:00Z")]
        // yours from the 5th waits until the room's logs back to then are here
        XCTAssertEqual(Feed.entries(s, room: "r1").map(\.id), ["2"])
        XCTAssertEqual(Feed.bottom(s, older: []), "2026-12-10T10:00:00Z")
        XCTAssertEqual(Feed.entries(s, room: "r1", older: [old]).map(\.id), ["2", "m", "3"])
        XCTAssertEqual(Feed.entries(s, room: "r1", ended: true).map(\.id), ["2", "m"])
        s.feedWhole = true
        XCTAssertEqual(Feed.entries(s, room: "r1").map(\.id), ["2", "m"])
    }

    func testOlderLogsAreKeptWhenTheFeedReloads() {
        let a = e("1", "rue", "film:1", at: "2026-12-16T10:00:00Z"), b = e("2", "ali", "film:2", at: "2026-12-10T10:00:00Z")
        let c = e("3", "ali", "film:3", at: "2026-12-01T10:00:00Z"), n = e("4", "rue", "film:4", at: "2026-12-17T10:00:00Z")
        // one came in and pushed b out of the newest: b joins the older ones
        XCTAssertEqual(Feed.keep([c], under: [a, b], new: snap([n, a], whole: false)).map(\.id), ["2", "3"])
        // everything in the feed is new: there may be logs between, so start again
        XCTAssertEqual(Feed.keep([c], under: [a, b], new: snap([n], whole: false)).count, 0)
    }

    func testPagesDontDisturbWhatsAbove() {
        let es = (0..<Feed.page).map { e("\($0)", "rue", "film:\($0)", note: "x", at: "2026-12-16T10:00:00Z") }
            + [e("a", "ali", "film:0", note: "y", at: "2026-11-01T10:00:00Z"), e("b", "mo", "film:0", at: "2026-10-01T10:00:00Z")]
        let one = Feed.pages(es, count: 1), two = Feed.pages(es, count: 2)
        XCTAssertEqual(two.prefix(one.count).map(\.id), one.map(\.id))
        XCTAssertEqual(two.last?.id, "g:film:0:1")
    }

    func testCorrectionsSayWhen() {
        var x = e("1", "me", "film:1", 8, at: "2026-12-01T10:00:00Z")
        x.context = .object(["was": .number(6), "fixed": .string("2026-12-18")])
        XCTAssertTrue(Feed.correction(x, mine: true, today: "2026-12-18")!.hasPrefix("Earlier today you gave it 3★"))
        XCTAssertTrue(Feed.correction(x, mine: true, today: "2026-12-20")!.hasPrefix("Until Friday"))
        XCTAssertFalse(Feed.correction(x, mine: true, today: "2027-02-20")!.contains("Friday"))
        x.context = .object(["was": .number(6)])
        XCTAssertTrue(Feed.correction(x, mine: true, today: "2026-12-20")!.hasPrefix("Earlier you gave it"))
    }

    func testTheEndOfASeason() {
        func season(_ n: Int, _ eps: Int) -> Work { var w = Work(id: "tv:1:s\(n)", kind: .tv, title: "Season \(n)"); w.length = eps; return w }
        let ss = [season(1, 10), season(2, 8)]
        XCTAssertEqual(RoomsKit.Progress(season: 1, episode: 6).nextUp(in: ss), "S1 E7")
        XCTAssertEqual(RoomsKit.Progress(season: 1, episode: 10).nextUp(in: ss), "S2 E1")
        XCTAssertNil(RoomsKit.Progress(season: 2, episode: 8).nextUp(in: ss))
        XCTAssertEqual(RoomsKit.Progress(season: 2, episode: 8).nextUp(in: []), "S2 E9")
    }

    func testScoreLines() {
        let g = FeedGroup(key: "film:1", entries: [e("1", "a", "film:1", 9, at: "x"), e("2", "b", "film:1", 9, at: "x")])
        XCTAssertEqual(g.scoreLine, "both 4½★")
        let three = FeedGroup(key: "film:1", entries: [e("1", "a", "film:1", 8, at: "x"), e("2", "b", "film:1", 8, at: "x"), e("3", "c", "film:1", 8, at: "x")])
        XCTAssertEqual(three.scoreLine, "all 4★")
        XCTAssertEqual(Feed.list(["a", "b", "c", "d", "e"]), "a, b and 3 more")
    }

    func testLinesStopAtFour() {
        let es = (0..<6).map { e("\($0)", "ali", "film:\($0 + 10)", at: "2026-12-1\(9 - $0)T00:00:00Z") }
        XCTAssertEqual(Feed.rows(es).map(\.id), ["l:0", "l:4"])
    }

    func testLikeLine() {
        var x = e("1", "rue", "film:1", at: "x")
        x.reactions = [Reaction(entryId: "1", userId: "mo"), Reaction(entryId: "1", userId: "me"), Reaction(entryId: "1", userId: "ali"), Reaction(entryId: "1", userId: "zed")]
        let names = ["mo": "mo", "ali": "ali"]
        XCTAssertEqual(Feed.likeLine(x, me: "me", name: { names[$0] }), "you, mo and 2 others liked this")
        x.reactions = [Reaction(entryId: "1", userId: "mo", kind: "laugh")]
        XCTAssertEqual(Feed.likeLine(x, me: "me", name: { names[$0] }), "mo laughed at this")
        x.reactions = [Reaction(entryId: "1", userId: "mo", kind: "laugh"), Reaction(entryId: "1", userId: "zed")]
        XCTAssertEqual(Feed.likeLine(x, me: "me", name: { names[$0] }), "mo and 1 other reacted to this")
    }

    func testSpoilersAreNotQuoted() {
        XCTAssertEqual(Feed.noteText("That last shot. ||She leaves|| Wow."), "That last shot. [spoiler] Wow.")
    }

    func testDemoFriendsAndRoom() async throws {
        let s = try demo()
        let snap = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(Feed.friendIds(snap), ["u-mo", "u-ali", "u-cass", "u-rue"])
        let friends = Feed.entries(snap)
        XCTAssertFalse(friends.contains { $0.userId == "u-juno" || $0.userId == "me" })
        let room = Feed.entries(snap, room: "r1")
        XCTAssertTrue(room.contains { $0.userId == "me" })
        XCTAssertTrue(Feed.rows(friends).contains { if case .group(let g) = $0 { return g.key == "film:1" } else { return false } })
    }

    func testDemoReactAndReply() async throws {
        let s = try demo()
        try await s.react(entryId: "e8", kind: "laugh", userId: "me")
        var snap = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(snap.feed.first { $0.id == "e8" }?.reactions?.first { $0.userId == "me" }?.kind, "laugh")
        try await s.react(entryId: "e8", kind: nil, userId: "me")
        let r = try await s.reply(entryId: "e8", body: "Taking one question.", userId: "me")
        snap = try await s.snapshot(for: s.data.me)
        let e8 = snap.feed.first { $0.id == "e8" }
        XCTAssertNil(e8?.reactions?.first { $0.userId == "me" })
        XCTAssertEqual(e8?.replies?.last?.body, "Taking one question."); XCTAssertEqual(e8?.replies?.last?.profile?.handle, "jord")
        try await s.deleteReply(id: r.id)
        do { _ = try await s.reply(entryId: "e8", body: "bastards", userId: "me"); XCTFail() } catch {}
    }
}

final class EveryoneAndPopularTests: XCTestCase {
    func testEveryoneIsMostTalkedAboutFirst() {
        var a = Entry(id: "a", userId: "u1", workId: "film:1", ratedOn: "2026-12-10", score: 8); a.createdAt = "2026-12-10T10:00:00Z"
        var b = Entry(id: "b", userId: "u2", workId: "film:2", ratedOn: "2026-12-12", score: 6); b.createdAt = "2026-12-12T10:00:00Z"
        var c = Entry(id: "c", userId: "u3", workId: "film:3", ratedOn: "2026-12-11", score: 9); c.createdAt = "2026-12-11T10:00:00Z"
        a.reactions = [Reaction(entryId: "a", userId: "x", kind: nil), Reaction(entryId: "a", userId: "y", kind: nil)]
        var hidden = Entry(id: "d", userId: "u4", workId: "film:4", ratedOn: "2026-12-12", score: 7); hidden.roomOnly = true
        let mine = Entry(id: "e", userId: "me", workId: "film:5", ratedOn: "2026-12-12", score: 7)
        XCTAssertEqual(Feed.everyone([a, b, c, hidden, mine, a], me: "me", week: "2026-12-09T00:00:00Z").map(\.id), ["a", "b", "c"])
        // a quiet week: this week's first, then what came before, newest first and private ones still left out
        XCTAssertEqual(Feed.everyone([a, b, c, hidden, mine], me: "me", week: "2026-12-12T00:00:00Z").map(\.id), ["b", "c", "a"])
        XCTAssertEqual(Feed.everyone([a, b, c, hidden, mine], me: "me", week: "2027-01-01T00:00:00Z").map(\.id), ["b", "c", "a"])
    }

    func testOpeningOlderLogsLeavesJustMeAlone() {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"))
        var room = Entry(id: "r", userId: "me", workId: "film:1", ratedOn: "2026-12-10", score: 8); room.roomOnly = true
        var mine = room; mine.id = "p"; mine.private = true
        let open = Entry(id: "o", userId: "me", workId: "film:2", ratedOn: "2026-12-10", score: 8)
        s.mine = [room, mine, open]
        XCTAssertEqual(Feed.forRooms(s).map(\.id), ["r"])
    }

    func testABusyWeekIsOnlyThatWeek() {
        let old = Entry(id: "old", userId: "u1", workId: "film:1", ratedOn: "2026-11-01", score: 8)
        let now = (0..<Feed.busy).map { Entry(id: "n\($0)", userId: "u2", workId: "film:\($0)", ratedOn: "2026-12-12", score: 7) }
        XCTAssertFalse(Feed.everyone(now + [old], me: "me", week: "2026-12-09").contains { $0.id == "old" })
        XCTAssertTrue(Feed.everyone(Array(now.dropLast()) + [old], me: "me", week: "2026-12-09").contains { $0.id == "old" })
    }

    func testPopularDealsTheKindsInTurn() {
        let trending: JSONValue = .object(["results": .array([
            .object(["media_type": .string("movie"), "id": .number(1), "title": .string("A"), "poster_path": .string("/a.jpg"), "release_date": .string("2026-01-02")]),
            .object(["media_type": .string("person"), "id": .number(2), "name": .string("Someone")]),
            .object(["media_type": .string("tv"), "id": .number(3), "name": .string("B"), "poster_path": .string("/b.jpg")]),
            .object(["media_type": .string("movie"), "id": .number(4), "title": .string("No poster")]),
        ])])
        let screen = Popular.screen(trending)
        XCTAssertEqual(screen.map(\.id), ["film:1", "tv:3"])
        XCTAssertEqual(screen[0].year, "2026")
        let books = Popular.books(.object(["works": .array([.object(["key": .string("/works/OL1W"), "title": .string("C"), "cover_i": .number(9)])])]))
        XCTAssertEqual(books.map(\.id), ["book:OL1W"])
        let dealt = Popular.deal([screen.filter { $0.kind == .film }, screen.filter { $0.kind == .tv }, books, []])
        XCTAssertEqual(dealt.map(\.id), ["film:1", "tv:3", "book:OL1W"])
    }
}
