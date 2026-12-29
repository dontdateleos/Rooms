import XCTest
@testable import RoomsKit

/// what the second audit found, held to
final class AuditTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) }

    func testANumberTooBigToHoldDoesNotBringTheAppDown() throws {
        let j = try json(#"{"a":1e19,"b":-1e300,"c":2010,"d":3.7,"e":-3.7}"#)
        XCTAssertNil(j["a"]?.int); XCTAssertNotNil(j["a"]?.string)
        XCTAssertNil(j["b"]?.int); XCTAssertNotNil(j["b"]?.string)
        XCTAssertEqual(j["c"]?.string, "2010"); XCTAssertEqual(j["c"]?.int, 2010)
        XCTAssertEqual(j["d"]?.int, 3); XCTAssertEqual(j["e"]?.int, -3); XCTAssertEqual(j["d"]?.string, "3.7")
        XCTAssertNil(Sources.year(fromUnix: .number(1e17)))
    }

    func testTheNextStepStopsWhereTheSeasonDoes() {
        XCTAssertEqual(NextStep.after("S1 E7", kind: "tv", lengths: [8, 8]), NextStep(label: "Watched E8", at: "S1 E8"))
        XCTAssertEqual(NextStep.after("S1 E8", kind: "tv", lengths: [8, 8]), NextStep(label: "Watched S2 E1", at: "S2 E1"))
        XCTAssertNil(NextStep.after("S2 E8", kind: "tv", lengths: [8, 8]), "that was the last one")
        XCTAssertEqual(NextStep.after("S3 E4", kind: "tv", lengths: [8, 8])?.at, "S3 E5", "a season we don't know")
        var one = Work(id: "tv:1:s1", kind: .tv, title: "Season 1"); one.length = 9
        var three = Work(id: "tv:1:s3", kind: .tv, title: "Season 3"); three.length = 6
        XCTAssertEqual(seasonLengths([three, one]), [9, 0, 6])
    }

    func testSearchedShowsAndGamesKnowTheDayTheyreOut() throws {
        let tv = Sources.shows(try json(#"{"results":[{"id":5,"name":"Later","first_air_date":"2031-02-03"},{"id":6,"name":"Unknown","first_air_date":""}]}"#), term: "later")
        XCTAssertEqual(tv.first?.release, "2031-02-03"); XCTAssertNil(tv.last?.release)
        let g = Sources.games(try json(#"[{"id":7,"name":"Soon","first_release_date":1924992000}]"#), term: "soon")
        XCTAssertEqual(g.first?.release, "2031-01-01")
        XCTAssertEqual(Sources.gameDetail(try json(#"[{"id":7,"first_release_date":1924992000}]"#), over: Work(id: "game:7", kind: .game, title: "Soon")).release, "2031-01-01")
        XCTAssertEqual(Sources.showDetail(try json(#"{"first_air_date":"2031-02-03"}"#), over: Work(id: "tv:5", kind: .tv, title: "Later")).release, "2031-02-03")
    }

    func testAChangeShowsOnTheLogBeforeItIsSent() {
        var e = Entry(id: "e1", userId: "me", workId: "film:1", ratedOn: "2026-12-01", score: 6, note: "Old")
        e.createdAt = "2026-12-01T00:00:00Z"
        let now = EntryDraft(workId: "film:1", ratedOn: "2026-12-02", score: 9, note: "  ", loved: ["the acting"], roomOnly: false, isPrivate: true).on(e)
        XCTAssertEqual(now.id, "e1"); XCTAssertEqual(now.score, 9); XCTAssertNil(now.note)
        XCTAssertEqual(now.private, true); XCTAssertEqual(now.createdAt, e.createdAt); XCTAssertEqual(now.loved, ["the acting"])
    }

    func testALogSentTwiceIsOneLog() async throws {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
        let s = try DemoService(json: Data(contentsOf: u))
        let me = s.data.me.id
        let d = EntryDraft(workId: "film:4", ratedOn: Stamp.today(), score: 8, id: "from-the-phone")
        let was = s.data.entries.count
        _ = try await s.save(d, userId: me, editId: nil)
        let again = try await s.save(d, userId: me, editId: nil)
        XCTAssertEqual(again.id, "from-the-phone"); XCTAssertEqual(s.data.entries.count, was + 1)
    }

    func testTheRowForANewLogCarriesItsId() throws {
        let d = EntryDraft(workId: "film:4", ratedOn: "2026-12-01", score: 8, id: "x")
        func keys(_ r: EntryRow) throws -> Set<String> { Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as! [String: Any]).keys) }
        XCTAssertFalse(try keys(EntryRow(draft: d, userId: "me")).contains("id"), "a change never sends one")
        XCTAssertTrue(try keys(EntryRow(draft: d, userId: "me", id: "x")).contains("id"))
    }

    func testTwoRoomsAreToldInOneGo() throws {
        let p = Ping.logged(Work(id: "film:1", kind: .film, title: "Heat"), score: 8, note: nil, by: "mo", room: "r1")
        XCTAssertNil(p.toRooms(["r1"]).rooms)
        XCTAssertEqual(p.toRooms(["r1", "r2"]).rooms, ["r1", "r2"]); XCTAssertEqual(p.toRooms(["r1", "r2"]).room, "r1")
    }

    func testYourLatestEntryIsFoundHoweverTheLogChanges() {
        func e(_ id: String, _ w: String) -> Entry { Entry(id: id, userId: "me", workId: w, ratedOn: "2026-12-01", score: 8) }
        var s = Snapshot(me: Profile(id: "me", handle: "me"), mine: [e("1", "film:1"), e("2", "film:1"), e("3", "tv:1:s1")])
        XCTAssertEqual(s.myEntry("film:1")?.id, "1")
        s.splitParts()
        XCTAssertEqual(s.myEntry("tv:1:s1")?.id, "3"); XCTAssertNil(s.myEntry("tv:1"))
        s.mine.removeFirst()
        XCTAssertEqual(s.myEntry("film:1")?.id, "2")
        s.mine = []
        XCTAssertFalse(s.logged("film:1"))
    }
}
