import XCTest
@testable import RoomsKit

final class LoveWordTests: XCTestCase {
    func testOldWordsReadAsToday() {
        XCTAssertEqual(LoveWord.now("the look", kind: .film), "how it looked")
        XCTAssertEqual(LoveWord.now("the pacing", kind: .book), "couldn't put it down")
        XCTAssertEqual(LoveWord.now("the writing", kind: .tv), "the story")
        XCTAssertEqual(LoveWord.now("the writing", kind: .book), "the writing")
        XCTAssertEqual(LoveWord.now("the acting", kind: .film), "the acting")
    }

    func testEntryLovedIsRenamedAndNotDoubled() throws {
        let json = #"{"id":"e1","user_id":"u","work_id":"film:1","rated_on":"2026-12-01","score":8,"loved":["the look","how it looked","the cast"],"private":true}"#
        let e = try JSONDecoder().decode(Entry.self, from: Data(json.utf8))
        XCTAssertEqual(e.loved, ["how it looked", "the acting"])
        XCTAssertEqual(e.private, true)
    }
}
