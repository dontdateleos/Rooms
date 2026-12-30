import XCTest
@testable import RoomsKit

final class ByYearTests: XCTestCase {
    private let me = Profile(id: "me", handle: "me")
    private func entry(_ id: String, _ work: String, _ score: Int, on: String, alone: Bool = false, context: JSONValue? = nil) -> Entry {
        var e = Entry(id: id, userId: "me", workId: work, ratedOn: on, score: score)
        e.private = alone
        e.context = context
        return e
    }
    private func snap(_ works: [(String, String?)], _ mine: [Entry], parts: [Entry] = []) -> Snapshot {
        var s = Snapshot(me: me)
        for (id, y) in works { s.works[id] = Work(id: id, kind: Kind(id: id), title: id, year: y) }
        s.mine = mine
        s.myParts = parts
        return s
    }

    func testItGoesByWhenItCameOutNotWhenYouLoggedIt() {
        let s = snap([("film:1", "1995"), ("film:2", "2023"), ("film:3", "2023"), ("film:4", nil), ("book:1", "2023")],
                     [entry("a", "film:1", 10, on: "2026-05-01"), entry("b", "film:2", 7, on: "2026-04-01"),
                      entry("c", "film:3", 9, on: "2024-01-01"), entry("d", "film:4", 9, on: "2026-01-01"), entry("e", "book:1", 9, on: "2026-01-01")])
        let shelf = ByYear.shelf(s, kind: .film, today: "2026-12-30")
        XCTAssertEqual(shelf.first, ByYear.Year(year: 2023, ids: ["film:3", "film:2"]))
        XCTAssertEqual(shelf.last, ByYear.Year(year: 1995, ids: ["film:1"]))
        // gaps for the last ten years only, and none above your newest
        XCTAssertEqual(shelf.map(\.year), [2023, 2022, 2021, 2020, 2019, 2018, 2017, 1995])
        // nothing to offer for books, so no gaps
        XCTAssertEqual(ByYear.shelf(s, kind: .book, today: "2026-12-30").map(\.year), [2023])
        XCTAssertEqual(ByYear.shelf(s, kind: .game, today: "2026-12-30"), [])
    }

    func testOnlyOldOnesMakeNoGaps() {
        let s = snap([("film:1", "1995"), ("film:2", "1982")], [entry("a", "film:1", 9, on: "2026-05-01"), entry("b", "film:2", 8, on: "2026-05-01")])
        XCTAssertEqual(ByYear.shelf(s, kind: .film, today: "2026-12-30").map(\.year), [1995, 1982])
    }

    func testTiesGoToYourOrderAndWhatYouPutDownIsLast() {
        var s = snap([("film:1", "2000"), ("film:2", "2000"), ("film:3", "2000")],
                     [entry("a", "film:1", 8, on: "2026-05-01"), entry("b", "film:2", 8, on: "2026-01-01"),
                      entry("c", "film:3", 10, on: "2026-06-01", context: .object(["how": .string("Didn't finish")]))])
        XCTAssertEqual(ByYear.best(s, kind: .film, year: 2000), ["film:1", "film:2", "film:3"])
        s.topLists = [TopList(id: "t", owner: "me", name: Rank.listName(.film))]
        s.topItems = [TopListItem(topListId: "t", workId: "film:2", rank: 1), TopListItem(topListId: "t", workId: "film:1", rank: 2)]
        XCTAssertEqual(ByYear.best(s, kind: .film, year: 2000), ["film:2", "film:1", "film:3"])
    }

    func testAPictureLeavesOutJustMe() {
        let s = snap([("film:1", "2000"), ("film:2", "2000"), ("tv:1", "2000")],
                     [entry("a", "film:1", 10, on: "2026-05-01", alone: true), entry("b", "film:2", 8, on: "2026-01-01")],
                     parts: [entry("p", "tv:1:s1", 9, on: "2026-01-01", alone: true)])
        XCTAssertEqual(ByYear.best(s, kind: .film, year: 2000), ["film:1", "film:2"])
        XCTAssertEqual(ByYear.best(s, kind: .film, year: 2000, shared: true), ["film:2"])
        XCTAssertEqual(ByYear.best(s, kind: .tv, year: 2000), ["tv:1"])
        XCTAssertEqual(ByYear.best(s, kind: .tv, year: 2000, shared: true), [])
    }

    func testWhatsMissingIsFromThatYearOutAndNotLogged() {
        let s = snap([("film:1", "2026")], [entry("a", "film:1", 8, on: "2026-05-01")])
        func w(_ id: String, _ y: String, _ r: String) -> Work { var w = Work(id: id, kind: .film, title: id, year: y); w.release = r; return w }
        let found = [w("film:1", "2026", "2026-01-01"), w("film:2", "2026", "2026-02-01"), w("film:2", "2026", "2026-02-01"),
                     w("film:3", "2026", "2026-12-31"), w("film:4", "2025", "2025-12-31")]
        XCTAssertEqual(ByYear.missing(found, s, year: 2026, today: "2026-12-30").map(\.id), ["film:2"])
    }
}
