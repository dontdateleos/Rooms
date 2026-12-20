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
