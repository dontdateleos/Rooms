import XCTest
@testable import RoomsKit

private func e(_ user: String, _ work: String, _ score: Int, _ on: String, quit: Bool = false) -> Entry {
    var x = Entry(id: user + work + on, userId: user, workId: work, ratedOn: on, score: score)
    if quit { x.context = .object(["done": .string("Walked out")]) }
    return x
}

final class ReviewTests: XCTestCase {
    func testJumpingTheShark() {
        let es = [
            e("me", "tv:3:s1", 9, "2026-10-01"), e("me", "tv:3:s2", 8, "2026-11-01"), e("me", "tv:3:s3", 4, "2026-12-02"),
            // mo's season 3 is episodes, which average to 4
            e("mo", "tv:3:s1", 10, "2026-10-03"), e("mo", "tv:3:s3e1", 5, "2026-12-03"), e("mo", "tv:3:s3e2", 3, "2026-12-04"),
            // a small dip isn't a jump
            e("me", "tv:1:s1", 8, "2026-11-01"), e("me", "tv:1:s2", 7, "2026-12-01"),
        ]
        let s = Review.sharks(es)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].show, "tv:3")
        XCTAssertEqual(s[0].fellSeason, 3)
        XCTAssertEqual(s[0].who, ["me", "mo"])
        XCTAssertEqual(s[0].peakSeason, 1)
        XCTAssertTrue(Review.sharks(es, period: "2026-11").isEmpty)
    }

    func testTheYear() {
        let es = [
            e("me", "film:1", 10, "2026-03-01"), e("me", "film:2", 6, "2026-04-01"), e("me", "book:1", 9, "2026-05-01"),
            e("me", "film:3", 3, "2026-06-01", quit: true), e("me", "film:9", 10, "2025-06-01"),
            e("mo", "film:2", 3, "2026-04-02"), e("rue", "film:2", 4, "2026-04-03"), e("me", "film:2", 4, "2026-07-01"),
        ]
        let y = Review.year("2026", me: "me", entries: es, members: ["me", "mo", "rue"]) { $0.hasPrefix("book") ? .book : .film }
        XCTAssertEqual(y.finished, 3, "what you walked out of isn't finished")
        XCTAssertEqual(y.byKind[.film], 2)
        XCTAssertEqual(y.top.map(\.workId), ["film:1", "book:1", "film:2"])
        XCTAssertEqual(y.gaveUp.map(\.workId), ["film:3"])
        XCTAssertEqual(y.roomWorst?.workId, "film:2")
        XCTAssertEqual(y.roomWorst?.scores.count, 3)
    }

    /// a picture you send never names what you kept to yourself; your own count still has it
    func testASharedYearKeepsYourSecrets() {
        var secret = e("me", "film:1", 10, "2026-03-01"); secret.private = true
        var walked = e("me", "film:2", 3, "2026-03-02", quit: true); walked.private = true
        var bad = e("me", "film:3", 1, "2026-03-03"); bad.private = true
        var old = e("me", "film:4", 10, "2026-12-25"); old.context = .object(["imported": .bool(true), "before": .bool(true)])
        var fall = e("me", "tv:1:s2", 2, "2026-04-02"); fall.private = true
        let es = [secret, walked, bad, old, fall, e("me", "tv:1:s1", 9, "2026-04-01"), e("mo", "film:3", 2, "2026-03-04"), e("me", "book:1", 8, "2026-05-01")]
        let own = Review.year("2026", me: "me", entries: es, members: ["me", "mo"]) { _ in .film }
        XCTAssertEqual(own.top.map(\.workId), ["film:1", "book:1", "film:3"], "nor is an undated import this year's")
        XCTAssertEqual(own.shark?.show, "tv:1")
        XCTAssertNil(own.roomWorst, "a room only counts what it can see")
        let sent = Review.year("2026", me: "me", entries: es, members: ["me", "mo"], forShare: true) { _ in .film }
        XCTAssertEqual(sent.top.map(\.workId), ["book:1"])
        XCTAssertTrue(sent.gaveUp.isEmpty)
        XCTAssertNil(sent.shark)
        XCTAssertEqual(sent.finished, own.finished)
    }

    func testAYearOfSeasonsAndEpisodesIsntEmpty() {
        var secret = e("me", "tv:3:s1", 10, "2026-05-01"); secret.private = true
        let es = [e("me", "tv:1:s1", 9, "2026-02-01"), e("me", "tv:1:s2", 7, "2026-03-01"), e("me", "tv:2:s1e1", 6, "2026-04-01"),
                  e("me", "tv:2:s1e2", 8, "2026-04-02"), secret, e("mo", "tv:4:s1", 10, "2026-01-01"), e("me", "tv:5:s1", 9, "2025-01-01")]
        let y = Review.year("2026", me: "me", entries: es, members: ["me"]) { _ in .tv }
        XCTAssertTrue(y.byParts)
        XCTAssertEqual(y.finished, 3)
        XCTAssertEqual(y.byKind, [.tv: 3])
        XCTAssertEqual(y.top.map(\.workId), ["tv:3", "tv:1", "tv:2"])
        XCTAssertEqual(y.top.map(\.score), [10, 8, 7])
        let sent = Review.year("2026", me: "me", entries: es, members: ["me"], forShare: true) { _ in .tv }
        XCTAssertEqual(sent.top.map(\.workId), ["tv:1", "tv:2"], "a season kept to yourself isn't named")
        XCTAssertEqual(sent.finished, 3)
        // one whole thing, and the count is what you finished, as the Journal has it
        let whole = Review.year("2026", me: "me", entries: es + [e("me", "film:1", 8, "2026-06-01")], members: ["me"]) { $0.hasPrefix("film") ? .film : .tv }
        XCTAssertFalse(whole.byParts)
        XCTAssertEqual(whole.finished, 1)
    }

    func testYourRankedOrderSettlesATie() {
        let es = [e("me", "film:1", 9, "2026-01-01"), e("me", "book:1", 9, "2026-02-01"), e("me", "film:2", 9, "2026-03-01"),
                  e("me", "film:3", 9, "2026-04-01"), e("me", "film:4", 10, "2026-01-02")]
        let y = Review.year("2026", me: "me", entries: es, members: ["me"], order: [.film: ["film:1", "film:2", "film:4"]]) { $0.hasPrefix("book") ? .book : .film }
        XCTAssertEqual(y.top.map(\.workId), ["film:4", "film:3", "film:1", "book:1", "film:2"], "stars first, then your order; what isn't placed keeps its spot")
    }

    func testTheRoomsYearOutlastsMidnight() {
        XCTAssertEqual(Review.roomYear(today: "2026-12-31"), "2026")
        XCTAssertEqual(Review.roomYear(today: "2027-01-01"), "2026")
        XCTAssertEqual(Review.roomYear(today: "2027-02-01"), "2027")
    }

    func testTheMonthsAwards() {
        let ms: Set<String> = ["a", "b", "c"]
        let es = [
            e("a", "film:1", 9, "2026-11-02"), e("b", "film:1", 10, "2026-11-03"),
            e("a", "film:2", 10, "2026-11-04"), e("b", "film:2", 3, "2026-11-05"),
            e("a", "film:3", 2, "2026-11-06", quit: true), e("c", "film:3", 3, "2026-11-07", quit: true),
            e("c", "tv:3:s1", 9, "2026-10-01"), e("c", "tv:3:s2", 4, "2026-11-08"),
            e("z", "film:9", 10, "2026-11-08"), e("a", "film:8", 10, "2026-12-01"),
        ]
        let aw = Review.awards(month: "2026-11", entries: es, members: ms)
        XCTAssertEqual(aw.map(\.kind), [.best, .argued, .shark, .gaveUp])
        XCTAssertEqual(aw.map(\.workId), ["film:1", "film:2", "tv:3", "film:3"])
        XCTAssertEqual(aw[3].quit, ["a", "c"])
        // a log kept to yourself, or brought in from another app, wins nothing
        var hid = e("a", "film:7", 10, "2026-11-09"); hid.private = true
        var brought = e("b", "film:7", 10, "2026-11-09"); brought.context = .object(["imported": .bool(true)])
        XCTAssertEqual(Review.awards(month: "2026-11", entries: es + [hid, brought], members: ms), aw)
        let jan = Review.awardsShown(today: "2027-01-03")
        XCTAssertEqual(jan?.month, "2026-12"); XCTAssertEqual(jan?.final, true)
        let dec = Review.awardsShown(today: "2026-12-18")
        XCTAssertEqual(dec?.month, "2026-12"); XCTAssertEqual(dec?.final, false); XCTAssertEqual(dec?.daysLeft, 13)
        XCTAssertEqual(Review.storyYear(today: "2026-12-18"), "2026")
        XCTAssertEqual(Review.storyYear(today: "2027-01-10"), "2026")
        XCTAssertNil(Review.storyYear(today: "2027-02-01"))
    }
}

final class ReviewDemoTests: XCTestCase {
    /// the demo's Slow Horses seasons, saved the way the app's CI screens save them
    func testDemoSeasonsMakeAShark() async throws {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
        let demo = try DemoService(json: Data(contentsOf: u))
        let me = demo.data.me.id
        let show = try XCTUnwrap(demo.data.works.first { $0.id == "tv:3" })
        for (user, n, score) in [(me, 1, 9), (me, 2, 8), (me, 3, 4), ("u-mo", 1, 9)] {
            let season = Work(id: "tv:3:s\(n)", kind: .tv, title: "Season \(n)")
            _ = try await demo.ensureWork(season, parents: [show])
            _ = try await demo.save(EntryDraft(workId: season.id, ratedOn: Stamp.today(), score: score), userId: user, editId: nil)
        }
        let s = try await demo.snapshot(for: demo.data.me)
        // your own seasons are kept apart from your whole titles
        let mine = s.myParts.filter { $0.workId.hasPrefix("tv:3:s") }
        XCTAssertEqual(mine.count, 3, "my seasons: \(mine.map(\.workId)) me=\(me)")
        let y = Review.year(String(Stamp.today().prefix(4)), me: me, entries: s.mine + s.myParts + s.feed, members: [me]) { s.work($0)?.kind }
        XCTAssertEqual(y.shark?.show, "tv:3")
    }
}
