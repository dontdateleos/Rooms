import XCTest
@testable import RoomsKit

final class RoomBoardTests: XCTestCase {
    private func entry(_ id: String, _ u: String, _ w: String, _ score: Int, on: String = "2026-12-01") -> Entry {
        var e = Entry(id: id, userId: u, workId: w, ratedOn: on, score: score); e.createdAt = on + "T10:00:00Z"; return e
    }
    private func snap() -> Snapshot {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"),
                         works: ["film:1": Work(id: "film:1", kind: .film, title: "Heat"), "film:2": Work(id: "film:2", kind: .film, title: "Thief"),
                                 "film:3": Work(id: "film:3", kind: .film, title: "Ali"), "film:4": Work(id: "film:4", kind: .film, title: "Collateral")])
        s.roomMembers = ["me", "mo", "rue", "ali"].map { RoomMember(roomId: "r1", userId: $0) } + [RoomMember(roomId: "r2", userId: "zed")]
        s.feed = [entry("a", "mo", "film:2", 9), entry("b", "rue", "film:2", 8), entry("c", "ali", "film:2", 6),
                  entry("d", "mo", "film:1", 8), entry("e", "rue", "film:1", 9),
                  entry("f", "ali", "film:3", 10), entry("g", "zed", "film:4", 10), entry("h", "mo", "film:4", 7)]
        s.mine = [entry("m", "me", "film:1", 8, on: "2026-12-05")]
        s.nows = [Now(userId: "mo", workId: "film:3", updatedAt: "2026-12-02", work: s.works["film:3"]),
                  Now(userId: "mo", workId: "film:4", updatedAt: "2026-12-01", work: s.works["film:4"]),
                  Now(userId: "zed", workId: "film:1", updatedAt: "2026-12-03", work: s.works["film:1"])]
        return s
    }

    func testWaitingIsWhatTheyLovedAndYouHavent() {
        let w = RoomBoard.waiting(snap(), roomId: "r1")
        // Heat is yours already; Thief has two lovers; Ali has one 5★; Collateral's 5★ is from outside the room
        XCTAssertEqual(w.map(\.workId), ["film:2", "film:3"])
        XCTAssertEqual(w[0].lovers, ["mo", "rue"])
    }

    func testOnNowIsOneEachFromTheRoom() {
        let n = RoomBoard.onNow(snap(), roomId: "r1")
        XCTAssertEqual(n.map(\.workId), ["film:3"])
    }

    func testLatelyIncludesYoursNewestFirst() {
        let l = RoomBoard.lately(snap(), roomId: "r1", limit: 3)
        XCTAssertEqual(l.first?.id, "m")
        XCTAssertFalse(l.contains { $0.userId == "zed" })
    }
}
