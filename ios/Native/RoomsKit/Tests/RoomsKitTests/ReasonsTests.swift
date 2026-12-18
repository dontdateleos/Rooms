import XCTest
@testable import RoomsKit

final class ReasonsTests: XCTestCase {
    func testBubblesFollowTheStars() {
        XCTAssertEqual(Reasons.band(1), 1)   // ½★
        XCTAssertEqual(Reasons.band(3), 1)   // 1½★
        XCTAssertEqual(Reasons.band(9), 4)   // 4½★ is loved it, not a favourite
        XCTAssertEqual(Reasons.band(10), 5)
        XCTAssertEqual(Reasons.question(2), "What went wrong?")
        XCTAssertEqual(Reasons.question(8), "What made it?")
        XCTAssertTrue(Reasons.of(4, kind: .tv).contains("jumped the shark"))
        XCTAssertFalse(Reasons.of(2, kind: .film).contains("the acting"))
        for k in Kind.allCases {
            for s in 1...10 {
                let r = Reasons.of(s, kind: k)
                XCTAssertTrue((5...7).contains(r.count), "\(k) \(s)")
                XCTAssertEqual(Set(r).count, r.count, "\(k) \(s) repeats")
                XCTAssertTrue(r.allSatisfy { $0.count <= 22 }, "\(k) \(s) has a long one")
            }
        }
    }

    private func e(_ w: String, _ s: Int, _ l: [String] = [], user: String = "me") -> Entry {
        var x = Entry(id: user + w, userId: user, workId: w, ratedOn: "2026-12-01", score: s)
        x.loved = l
        return x
    }

    func testYourPeopleSay() {
        let t = Reasons.tally([e("film:1", 9, ["the acting", "person:Al Pacino"], user: "mo"),
                               e("film:1", 7, ["the acting", "too long"], user: "rue"),
                               e("film:1", 8, ["the acting", "person:Al Pacino", "the acting"], user: "ali")])
        XCTAssertEqual(t.map(\.key), ["the acting", "person:Al Pacino", "too long"])
        XCTAssertEqual(t.map(\.n), [3, 2, 1])
    }

    func testYourUsualBubblesComeFirst() {
        let list = ["the acting", "the story", "great lines", "kept me hooked"]
        let mine = [e("film:1", 8, ["kept me hooked", "great lines"]), e("film:2", 8, ["kept me hooked", "great lines"]),
                    e("film:3", 8, ["kept me hooked", "the story"])]
        let o = Reasons.ordered(list, mine: mine)
        XCTAssertEqual(o.list, ["kept me hooked", "great lines", "the acting", "the story"])
        XCTAssertEqual(o.usual, ["kept me hooked", "great lines"])
        XCTAssertEqual(Reasons.ordered(list, mine: []).list, list)
    }

    func testTheSharkNudge() {
        let mine = [e("tv:3:s1", 9), e("tv:3:s2", 8), e("tv:3:s2e1", 10), e("tv:4:s1", 10)]
        let n = Reasons.sharkNudge(workId: "tv:3:s3", score: 4, mine: mine)
        XCTAssertEqual(n?.season, 1); XCTAssertEqual(n?.score, 9)
        XCTAssertNil(Reasons.sharkNudge(workId: "tv:3:s3", score: 7, mine: mine))
        XCTAssertNil(Reasons.sharkNudge(workId: "tv:3:s3e2", score: 2, mine: mine))
        XCTAssertNil(Reasons.sharkNudge(workId: "tv:3:s1", score: 2, mine: mine))
    }
}
