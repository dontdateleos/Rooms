import XCTest
@testable import RoomsKit

final class SymbolsTests: XCTestCase {
    /// the drawn set, read from the app's assets
    private var drawn: Set<String> {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../Rooms/Assets.xcassets/Symbols").standardized
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return Set(names.filter { $0.hasSuffix(".imageset") }.map { String($0.dropFirst(4).dropLast(9)) })
    }

    func testEveryReasonHasADrawnSymbol() {
        let d = drawn
        XCTAssertFalse(d.isEmpty)
        for kind in [Kind.film, .tv, .book, .game] { for score in stride(from: 2, through: 10, by: 2) {
            for r in Reasons.of(score, kind: kind) {
                guard let s = Symbols.reason(r) else { return XCTFail("no symbol for \(r)") }
                XCTAssertTrue(d.contains(s), "\(s) isn't drawn")
            }
        } }
        XCTAssertNil(Symbols.reason("person:Al Pacino"))
    }

    func testRoomsAndKindsAreDrawn() {
        let d = drawn
        for s in Symbols.rooms { XCTAssertTrue(d.contains(s), s) }
        for k in [Kind.film, .tv, .book, .game] { XCTAssertTrue(d.contains(Symbols.kind(k))) }
        XCTAssertEqual(Set(Symbols.rooms).count, Symbols.rooms.count)
    }

    func testARoomWithoutOneStillGetsTheSameSymbol() {
        let r = Room(id: "8d6f0c1e-1111-4a3b-9c2d-0e1f2a3b4c5d", name: "The Pit")
        XCTAssertEqual(Symbols.room(r), Symbols.room(r))
        XCTAssertTrue(Symbols.rooms.contains(Symbols.room(r)))
        XCTAssertEqual(Symbols.room(Room(id: r.id, name: "x", symbol: "cat")), "cat")
        XCTAssertNotEqual(Symbols.room(Room(id: r.id, name: "x", symbol: "nope")), "nope")
    }

    func testYearCountsEachSymbolOncePerLog() {
        func e(_ l: [String]) -> Entry { var x = Entry(id: UUID().uuidString, userId: "u", workId: "w", ratedOn: "2026-01-01", score: 8); x.loved = l; return x }
        let y = Symbols.year([e(["kept me hooked", "couldn't put it down"]), e(["kept me hooked"]), e(["the acting"]), e(["person:Al"])])
        XCTAssertEqual(y.first?.symbol, "hook"); XCTAssertEqual(y.first?.n, 2)
        XCTAssertEqual(y.count, 2)
    }
}
