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
}
