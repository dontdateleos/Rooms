import XCTest
@testable import RoomsKit

final class AITests: XCTestCase {
    func testAPickReadsAsTheServerSendsIt() throws {
        let json = #"{"id":"a1","action":"log","kind":"film","title":"Heat","year":"1995","work_id":null,"score":8,"day":"2026-12-20","note":"The diner scene","reason":null,"run":null,"from_label":"Grok","status":"waiting","created_at":"2026-12-21T01:00:00.12345+00:00"}"#
        let p = try JSONDecoder().decode(AIPick.self, from: Data(json.utf8))
        XCTAssertEqual(p.action, .log)
        XCTAssertEqual(p.kind, .film)
        XCTAssertEqual(p.score, 8)
        XCTAssertEqual(p.sender, "Grok")
        XCTAssertEqual(p.line, "\u{201C}The diner scene\u{201D} · " + AI.when("2026-12-20"))
        XCTAssertEqual(p.asImport, ImportItem(title: "Heat", year: "1995", kind: .film))
    }

    func testLinesForEachKindOfPick() {
        XCTAssertEqual(AIPick(id: "1", action: .upNext, title: "Past Lives", reason: "Because you gave Aftersun 5.").line, "Because you gave Aftersun 5.")
        XCTAssertEqual(AIPick(id: "2", action: .upNext, title: "Past Lives").line, "For your Up next")
        XCTAssertEqual(AIPick(id: "3", action: .run, title: "Thief", run: "Heist films").line, "For Heist films")
        XCTAssertEqual(AIPick(id: "4", action: .log, title: "Heat", from: "Claude").line, "You told Claude")
        XCTAssertEqual(AIPick(id: "5", action: .log, title: "Heat").sender, "Your AI")
    }

    func testWhen() {
        XCTAssertEqual(AI.when("2026-12-21", today: "2026-12-21"), "today")
        XCTAssertEqual(AI.when("2026-12-20", today: "2026-12-21"), "yesterday")
        XCTAssertEqual(AI.when("2026-12-19", today: "2026-12-21"), "Sat 19 Dec")
    }

    func testTheBriefingCarriesTheKeyAndOnlyWhatTheKeyCanDo() {
        let read = AI.briefing(key: "prk_abc", canRead: true)
        XCTAssertTrue(read.contains("prk_abc"))
        XCTAssertTrue(read.contains("/rest/v1/rpc/ai_read"))
        XCTAssertTrue(read.contains("/rest/v1/rpc/ai_send"))
        XCTAssertTrue(read.contains(SupabaseService.anonKey))
        let send = AI.briefing(key: "prk_abc", canRead: false)
        XCTAssertFalse(send.contains("ai_read"))
        XCTAssertTrue(send.contains("ai_send"))
    }

    func testTheDemoHasAKeyAndPicksWaiting() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
        let demo = try DemoService(json: Data(contentsOf: url))
        let keys = try await demo.aiKeys()
        XCTAssertEqual(keys.map(\.label), ["Grok"])
        var picks = try await demo.aiPicks()
        XCTAssertEqual(picks.map(\.action), [.upNext, .log])
        XCTAssertNotNil(picks[0].workId)
        try await demo.decideAIPick(picks[0].id, taken: true)
        picks = try await demo.aiPicks()
        XCTAssertEqual(picks.map(\.action), [.log])
        let k = try await demo.makeAIKey(label: "Claude", canRead: false)
        XCTAssertTrue(k.hasPrefix("prk_"))
        let after = try await demo.aiKeys()
        XCTAssertEqual(after.map(\.label), ["Claude", "Grok"])
        try await demo.revokeAIKey(after[0].id)
        let left = try await demo.aiKeys()
        XCTAssertEqual(left.map(\.label), ["Grok"])
    }
}
