import XCTest
@testable import RoomsKit

final class ExportTests: XCTestCase {
    func testKeepsEverythingAndReadsWell() throws {
        let got = try Export.pretty(Data(#"{"profile":{"handle":"mo"},"entries":[{"note":"a/b, café"}]}"#.utf8))
        let text = String(decoding: got, as: UTF8.self)
        XCTAssertTrue(text.contains("a/b, café"))
        XCTAssertTrue(text.contains("\n"))
    }
    func testAnythingElseIsNotAFile() {
        XCTAssertThrowsError(try Export.pretty(Data("null".utf8)))
        XCTAssertThrowsError(try Export.pretty(Data(#"{"message":"no"}"#.utf8)))
        XCTAssertThrowsError(try Export.pretty(Data(#"{"profile":null}"#.utf8)))
    }
    func testName() { XCTAssertEqual(Export.fileName(today: "2026-12-23"), "print-run-2026-12-23.json") }
}
