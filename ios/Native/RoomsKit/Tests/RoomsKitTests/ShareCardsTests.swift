import XCTest
@testable import RoomsKit

final class ShareCardsTests: XCTestCase {
    private func snap() -> Snapshot {
        Snapshot(me: Profile(id: "me", handle: "jord"),
                 works: ["film:1": Work(id: "film:1", kind: .film, title: "Heat"), "film:2": Work(id: "film:2", kind: .film, title: "Zone"),
                         "tv:3": Work(id: "tv:3", kind: .tv, title: "Slow Horses"), "book:4": Work(id: "book:4", kind: .book, title: "Book"),
                         "film:5": Work(id: "film:5", kind: .film, title: "Old")])
    }

    func testYourWeekIsTheLastSevenDaysBestFirst() {
        var s = snap()
        s.mine = [Entry(id: "a", userId: "me", workId: "film:1", ratedOn: "2026-12-19", score: 9),
                  Entry(id: "b", userId: "me", workId: "tv:3", ratedOn: "2026-12-18", score: 8),
                  Entry(id: "c", userId: "me", workId: "film:2", ratedOn: "2026-12-14", score: 10),
                  Entry(id: "d", userId: "me", workId: "book:4", ratedOn: "2026-12-15", score: 6),
                  Entry(id: "e", userId: "me", workId: "film:5", ratedOn: "2026-12-10", score: 10)]
        var secret = Entry(id: "f", userId: "me", workId: "film:9", ratedOn: "2026-12-19", score: 10)
        secret.private = true
        s.mine.append(secret)
        let w = ShareCards.week(s, today: "2026-12-20")
        XCTAssertEqual(w?.entries.map(\.id), ["c", "a", "b", "d"])
        XCTAssertEqual(w?.count, 4)
        XCTAssertEqual(w?.mix, "2 films, a show, a book")
        XCTAssertNil(ShareCards.week(s, today: "2027-01-30"))
        XCTAssertEqual(ShareCards.mix([.film, .book]), "a film and a book")
    }

    func testARoomsYearPutsSharedFavouritesFirst() {
        var s = snap()
        s.roomMembers = ["me", "rue", "mo"].map { RoomMember(roomId: "r", userId: $0) }
        s.taste = [Entry(id: "1", userId: "me", workId: "film:1", ratedOn: "2026-03-01", score: 9),
                   Entry(id: "2", userId: "rue", workId: "film:1", ratedOn: "2026-03-02", score: 9),
                   Entry(id: "3", userId: "mo", workId: "film:2", ratedOn: "2026-04-01", score: 10),
                   Entry(id: "4", userId: "me", workId: "tv:3", ratedOn: "2026-05-01", score: 8),
                   Entry(id: "5", userId: "mo", workId: "tv:3", ratedOn: "2026-05-02", score: 6),
                   Entry(id: "6", userId: "me", workId: "film:5", ratedOn: "2025-12-01", score: 10)]
        // a film you both hated isn't the best of anything, nor is one seen years ago
        var old = Entry(id: "9", userId: "mo", workId: "book:4", ratedOn: "2026-05-02", score: 10)
        old.context = .object(["before": .bool(true)])
        s.taste += [Entry(id: "7", userId: "me", workId: "film:5", ratedOn: "2026-06-01", score: 2),
                    Entry(id: "8", userId: "rue", workId: "film:5", ratedOn: "2026-06-01", score: 1), old]
        let y = ShareCards.roomYear(s, roomId: "r", year: "2026")
        XCTAssertEqual(y.map(\.workId), ["film:1", "tv:3", "film:2"])
        XCTAssertEqual(y[0].lovers, ["me", "rue"])
        XCTAssertEqual(y[1].average, 7)
    }
}
