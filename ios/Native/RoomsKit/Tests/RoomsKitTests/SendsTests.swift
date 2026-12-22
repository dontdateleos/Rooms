import XCTest
@testable import RoomsKit

final class SendsTests: XCTestCase {
    private func snap() -> Snapshot {
        var s = Snapshot(me: Profile(id: "me", handle: "me"),
                         people: ["rue": Profile(id: "rue", handle: "rue"), "mo": Profile(id: "mo", handle: "mo"), "zed": Profile(id: "zed", handle: "zed")],
                         works: ["film:1": Work(id: "film:1", kind: .film, title: "Heat")])
        s.roomMembers = [RoomMember(roomId: "r", userId: "me"), RoomMember(roomId: "r", userId: "rue")]
        // mo and you follow each other; you follow zed, who doesn't follow back
        s.follows = [Follow(follower: "me", followee: "mo"), Follow(follower: "me", followee: "zed")]
        s.followers = [Follow(follower: "mo", followee: "me")]
        return s
    }

    func testYouCanTellRoomMatesAndMutualFollowsOnly() {
        XCTAssertEqual(snap().handTo, ["mo", "rue"])
    }

    func testRepliesToYourLogReachTheBell() {
        var s = snap()
        var e = Entry(id: "e1", userId: "me", workId: "film:1", ratedOn: Stamp.today(), score: 8)
        let at = Stamp.iso(Date())
        e.replies = [Reply(id: "a", entryId: "e1", userId: "mo", body: "Agreed. ||He dies||", createdAt: at),
                     Reply(id: "b", entryId: "e1", userId: "me", body: "Thought so", createdAt: at)]
        s.mine = [e]
        let n = Notes.list(s).filter { $0.kind == .reply }
        XCTAssertEqual(n.map(\.personId), ["mo"], "your own words aren't news to you")
        XCTAssertEqual(n[0].note, "Agreed. [spoiler]")
        XCTAssertEqual(n[0].entryId, "e1")
        XCTAssertEqual(Notes.line(n[0], title: "Heat"), "replied to you about Heat")
    }

    func testAHandoverWaitsInTheBellUntilAnswered() {
        var s = snap()
        s.handovers = [Handover(id: "h", sender: "rue", recipient: "me", workId: "film:1", note: "the shootout", createdAt: "2026-12-19T10:00:00Z"),
                       Handover(id: "o", sender: "me", recipient: "mo", workId: "film:1", createdAt: "2026-12-19T09:00:00Z")]
        let n = Notes.list(s).filter { $0.kind == .handover }
        XCTAssertEqual(n.map(\.handoverId), ["h"])
        XCTAssertEqual(Notes.line(n[0], title: "Heat"), "says watch Heat")
        XCTAssertEqual(n[0].note, "the shootout")
        XCTAssertEqual(s.toldAbout("film:1"), ["mo"])
        s.handovers[0].actedAt = "2026-12-19T11:00:00Z"
        XCTAssertTrue(Notes.list(s).filter { $0.kind == .handover }.isEmpty)
    }
}
