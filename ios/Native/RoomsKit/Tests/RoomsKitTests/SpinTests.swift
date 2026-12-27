import XCTest
@testable import RoomsKit

final class SpinTests: XCTestCase {
    private func film(_ n: Int, _ length: Int? = nil, release: String? = nil) -> Work {
        var w = Work(id: "film:\(n)", kind: .film, title: "F\(n)", year: "2023"); w.length = length; w.release = release; return w
    }
    private func snap(_ next: [Work]) -> Snapshot {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), people: ["mo": Profile(id: "mo", handle: "mo")],
                         works: Dictionary(uniqueKeysWithValues: next.map { ($0.id, $0) }))
        s.upNext = next.map { ListItem(listId: "l", workId: $0.id) }
        return s
    }

    func testTheReelIsUpNextWithoutWhatYouCantStart() {
        var s = snap([film(1), film(2), film(3), film(4), film(5), film(6, release: "2027-03-01"), film(7)])
        s.mine = [Entry(id: "a", userId: "me", workId: "film:7", ratedOn: "2026-12-01", score: 8)]
        let p = Spin.pool(s, popular: [film(20)], today: "2026-12-27")
        XCTAssertEqual(Set(p.works.map(\.id)), ["film:1", "film:2", "film:3", "film:4", "film:5"])
        XCTAssertEqual(p.line, "5 from your Up next")
    }

    func testPopularTitlesFillOutAShortOne() {
        let s = snap([film(1), film(2)])
        let p = Spin.pool(s, popular: [film(2), film(20), film(21, release: "2027-01-05"), film(22), film(23), film(24), film(25)], today: "2026-12-27")
        XCTAssertEqual(p.works.count, 6)
        XCTAssertEqual(p.saved, 2)
        XCTAssertFalse(p.works.contains { $0.id == "film:21" }, "not out yet")
        XCTAssertEqual(p.line, "2 from your Up next, 4 popular")
        XCTAssertEqual(Spin.pool(snap([]), popular: [film(20)], today: "2026-12-27").line, "1 popular this week")
        XCTAssertEqual(Spin.pool(snap([]), today: "2026-12-27").line, "")
    }

    func testHowLongOnlyPromisesWhatItKnows() {
        let show = Work(id: "tv:1", kind: .tv, title: "S"), unknown = film(9)
        XCTAssertTrue(Spin.fits(film(1, 89), .short))
        XCTAssertFalse(Spin.fits(film(1, 90), .short))
        XCTAssertTrue(Spin.fits(film(1, 120), .two))
        XCTAssertFalse(Spin.fits(film(1, 121), .two))
        XCTAssertTrue(Spin.fits(film(1, 170), .long))
        XCTAssertTrue(Spin.fits(show, .long))
        XCTAssertFalse(Spin.fits(show, .two))
        XCTAssertEqual(Spin.Time.allCases.filter { Spin.fits(unknown, $0) }, [.any])
        // a fuller copy, once it's been looked up, counts
        let s = snap([unknown])
        XCTAssertTrue(Spin.pool(s, time: .short, today: "2026-12-27").works.isEmpty)
        XCTAssertEqual(Spin.pool(s, time: .short, today: "2026-12-27", known: ["film:9": film(9, 80)]).works.count, 1)
    }

    func testItNeverStopsOnTheSameOneTwiceAndEveryOtherIsAsLikely() {
        // every roll it could get, once each, covers every other one exactly once
        XCTAssertEqual((0..<4).map { r in Spin.next(count: 5, last: 2, roll: { _ in r }) }, [0, 1, 3, 4])
        XCTAssertEqual((0..<5).map { r in Spin.next(count: 5, last: nil, roll: { _ in r }) }, [0, 1, 2, 3, 4])
        XCTAssertEqual(Spin.next(count: 1, last: 0), 0)
        for _ in 0..<200 { XCTAssertNotEqual(Spin.next(count: 3, last: 1), 1) }
    }

    func testItComesToRestOnTheOneChosenEitherWay() {
        for count in [1, 2, 5, 24] {
            for target in 0..<count {
                for from in [-7, 0, 13] {
                    let on = Spin.stop(from: from, on: target, count: count, forward: true)
                    let back = Spin.stop(from: from, on: target, count: count, forward: false)
                    XCTAssertEqual(Spin.place(on, of: count), target)
                    XCTAssertEqual(Spin.place(back, of: count), target)
                    XCTAssertTrue((18..<18 + count).contains(on - from))
                    XCTAssertTrue((18..<18 + count).contains(from - back))
                }
            }
        }
    }

    func testItSaysWhyAndWhat() {
        var s = snap([film(1, 106)])
        XCTAssertNil(Spin.why(s, "film:1"))
        s.feed = [Entry(id: "a", userId: "mo", workId: "film:1", ratedOn: "2026-12-01", score: 8)]
        XCTAssertEqual(Spin.why(s, "film:1")?.text, "mo gave it 4★")
        s.feed = [Entry(id: "a", userId: "mo", workId: "film:1", ratedOn: "2026-12-01", score: 3)]
        XCTAssertNil(Spin.why(s, "film:1"), "a bad score isn't a reason")
        XCTAssertEqual(Spin.facts(film(1, 106)), "Film · 2023 · 1 h 46 min")
        XCTAssertEqual(Spin.facts(film(1, 120)), "Film · 2023 · 2 h")
        XCTAssertEqual(Spin.facts(Work(id: "tv:1", kind: .tv, title: "S")), "TV")
    }

    // MARK: "Seen any of these?" and the year card

    func testSomeoneIsNewUntilTheyveLoggedThreeThings() {
        var s = snap([])
        func log(_ id: String) -> Entry { Entry(id: id, userId: "me", workId: id, ratedOn: "2026-12-01", score: 8) }
        XCTAssertTrue(SearchIdeas.isNew(s))
        // three episodes of one show are one thing
        s.myParts = [log("tv:1:s1e1"), log("tv:1:s1e2"), log("tv:1:s1e3")]
        s.mine = [log("film:1")]
        XCTAssertTrue(SearchIdeas.isNew(s))
        s.mine.append(log("film:2"))
        XCTAssertFalse(SearchIdeas.isNew(s))
    }

    func testFamousTitlesKeepToTheKindsChosen() {
        let all = [film(1), film(2), Work(id: "tv:1", kind: .tv, title: "S"), Work(id: "book:1", kind: .book, title: "B")]
        XCTAssertEqual(SearchIdeas.famous(all, kinds: Kind.allCases).map(\.id), ["film:1", "tv:1", "book:1", "film:2"])
        XCTAssertEqual(SearchIdeas.famous(all, kinds: [.film]).map(\.id), ["film:1", "film:2"])
    }

    func testTheYearCardIsForDecemberAndJanuaryUntilItsClosed() {
        XCTAssertEqual(Review.yearCard(today: "2026-12-27", done: ""), "2026")
        XCTAssertEqual(Review.yearCard(today: "2027-01-31", done: "2025"), "2026")
        XCTAssertNil(Review.yearCard(today: "2027-01-03", done: "2026"))
        XCTAssertNil(Review.yearCard(today: "2027-02-01", done: ""))
    }
}
