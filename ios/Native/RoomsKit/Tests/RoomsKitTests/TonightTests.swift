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
}
