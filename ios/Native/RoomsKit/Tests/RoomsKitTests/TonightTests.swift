import XCTest
@testable import RoomsKit

final class TonightTests: XCTestCase {
    private func works() -> [String: Work] {
        ["film:1": Work(id: "film:1", kind: .film, title: "One"), "film:2": Work(id: "film:2", kind: .film, title: "Two"),
         "book:3": Work(id: "book:3", kind: .book, title: "Three"), "film:4": Work(id: "film:4", kind: .film, title: "Logged")]
    }

    func testTonightPutsWhatYourPeopleLovedFirstAndSaysWhy() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), people: ["rue": Profile(id: "rue", handle: "rue")], works: works())
        s.upNext = ["book:3", "film:1", "film:2", "film:4"].map { ListItem(listId: "l", workId: $0) }
        s.feed = [Entry(id: "a", userId: "rue", workId: "film:2", ratedOn: "2026-12-01", score: 9)]
        s.mine = [Entry(id: "b", userId: "me", workId: "film:4", ratedOn: "2026-12-02", score: 6)]
        let picks = Tonight.picks(s, today: "2026-12-20", on: { $0 == "film:1" ? ["Netflix"] : [] })
        XCTAssertEqual(picks.map(\.work.id), ["film:2", "film:1", "book:3"])
        XCTAssertEqual(picks[0].reason, "rue gave it 4½★")
        XCTAssertEqual(picks[0].who, "rue")
        XCTAssertEqual(picks[1].reason, "On Netflix")
        XCTAssertEqual(picks[2].reason, "From your Up next")
    }

    func testTonightCountsABadScoreAgainstItAndKeepsYourOrder() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), people: ["rue": Profile(id: "rue", handle: "rue")], works: works())
        s.upNext = ["film:1", "film:2"].map { ListItem(listId: "l", workId: $0) }
        s.feed = [Entry(id: "a", userId: "rue", workId: "film:1", ratedOn: "2026-12-01", score: 2)]
        XCTAssertEqual(Tonight.picks(s, today: "2026-12-20").map(\.work.id), ["film:2", "film:1"])
        // what they say now is what counts, not what they said first
        s.feed = [Entry(id: "a", userId: "rue", workId: "film:1", ratedOn: "2026-11-01", score: 10),
                  Entry(id: "b", userId: "rue", workId: "film:1", ratedOn: "2026-12-01", score: 3)]
        XCTAssertEqual(Tonight.picks(s, today: "2026-12-20").first?.work.id, "film:2")
        // nobody's said anything: your own order
        s.feed = []
        s.upNext = [ListItem(listId: "l", workId: "film:1", position: 1), ListItem(listId: "l", workId: "film:2", position: 0)]
        XCTAssertEqual(Tonight.picks(s, today: "2026-12-20").map(\.work.id), ["film:2", "film:1"])
    }

    func testYourMonthLeavesOutWhatYouGaveUpOn() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: works())
        var gave = Entry(id: "b", userId: "me", workId: "film:2", ratedOn: "2026-12-09", score: 9)
        gave.context = .object(["done": .string("Dropped it")])
        var before = Entry(id: "c", userId: "me", workId: "film:4", ratedOn: "2026-12-09", score: 10)
        before.context = .object(["before": .bool(true)])
        s.mine = [Entry(id: "a", userId: "me", workId: "film:1", ratedOn: "2026-12-02", score: 7), gave, before]
        let m = MonthSoFar.of(s, today: "2026-12-20")
        XCTAssertEqual(m?.count, 1)
        XCTAssertEqual(m?.best?.id, "a")
    }

    func testHeadlineDoesNotCountWhatYoureOnTwice() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: works())
        s.upNext = ["film:1", "film:2"].map { ListItem(listId: "l", workId: $0) }
        s.nows = [Now(userId: "me", workId: "film:1", startedOn: "2026-12-19", at: nil, updatedAt: nil, work: nil),
                  Now(userId: "me", workId: "book:3", startedOn: "2026-12-19", at: nil, updatedAt: nil, work: nil)]
        XCTAssertEqual(Library.upNext(s, today: "2026-12-20").count, 3)
        XCTAssertEqual(Library.waiting(s, today: "2026-12-20"), 1)
    }

    func testYourMonthCountsWeeksBestAndMix() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: works())
        s.mine = [
            Entry(id: "a", userId: "me", workId: "film:1", ratedOn: "2026-12-02", score: 7),
            Entry(id: "b", userId: "me", workId: "film:2", ratedOn: "2026-12-09", score: 9),
            Entry(id: "c", userId: "me", workId: "book:3", ratedOn: "2026-12-16", score: 6),
            Entry(id: "d", userId: "me", workId: "film:4", ratedOn: "2026-11-20", score: 5),
        ]
        let m = MonthSoFar.of(s, today: "2026-12-20")
        XCTAssertEqual(m?.name, "December")
        XCTAssertEqual(m?.count, 3)
        XCTAssertEqual(m?.weeks, [1, 1, 1])
        XCTAssertEqual(m?.best?.id, "b")
        XCTAssertEqual(m?.mix.first?.kind, .film)
        XCTAssertEqual(m?.mix.first?.n, 2)
        XCTAssertEqual(m?.against, "2 more than November")
        XCTAssertNil(MonthSoFar.of(s, today: "2027-02-03"))
    }

    func testComingOutTakesTheHandPickedThenTheMostHypedOfEachSoonestFirst() {
        func item(_ id: String, _ k: Kind, _ d: String, _ h: Double) -> OutSoon.Item {
            OutSoon.Item(work: Work(id: id, kind: k, title: id), date: d, hype: h)
        }
        let big = [item("book:1", .book, "2027-02-01", 0), item("film:old", .film, "2026-11-01", 0)]
        let films = [item("film:1", .film, "2027-01-10", 90), item("film:2", .film, "2027-03-01", 50), item("film:dull", .film, "2027-01-05", 5)]
        let games = [item("game:1", .game, "2027-01-20", 40)]
        let got = OutSoon.pick(big: big, queues: [films, [], games], today: "2026-12-20", until: "2027-04-19")
        XCTAssertEqual(got.map(\.id), ["film:1", "game:1", "book:1", "film:2"])
        XCTAssertEqual(got[0].work.release, "2027-01-10")
        XCTAssertEqual(OutSoon.pick(big: big, queues: [films], today: "2026-12-20", until: "2027-04-19", kinds: [.book]).map(\.id), ["book:1"])
        let parsed = OutSoon.screen(.object(["results": .array([.object(["id": .number(7), "title": .string("A"), "release_date": .string("2027-01-02"), "popularity": .number(12.5)])])]), kind: .film)
        XCTAssertEqual(parsed.first?.id, "film:7")
        XCTAssertEqual(parsed.first?.hype, 12.5)
    }
}
