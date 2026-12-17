import XCTest
@testable import RoomsKit

final class ScoreTests: XCTestCase {
    func testStarsMatchIndexHtml() {
        for s in 0...10 { XCTAssertEqual(Score.stars(s), Reference.stars[s], "starNum(\(s))") }
    }
    func testLabelNeverUsesDecimals() {
        XCTAssertEqual(Score.label(9), "4½★")
        XCTAssertEqual(Score.label(1), "½★")
        XCTAssertEqual(Score.label(10), "5★")
        for s in 1...10 { XCTAssertFalse(Score.label(s).contains(".")) }
    }
    func testDragToScore() {
        XCTAssertEqual(Score.fromFraction(0), 1)
        XCTAssertEqual(Score.fromFraction(0.05), 1)
        XCTAssertEqual(Score.fromFraction(0.12), 2)
        XCTAssertEqual(Score.fromFraction(0.5), 5)
        XCTAssertEqual(Score.fromFraction(0.91), 10)
        XCTAssertEqual(Score.fromFraction(2), 10)
    }
    func testFill() {
        XCTAssertEqual(Score.fill(7), [1, 1, 1, 0.5, 0])
        XCTAssertEqual(Score.fill(10), [1, 1, 1, 1, 1])
        XCTAssertEqual(Score.fill(1), [0.5, 0, 0, 0, 0])
    }
}

final class CharacterTests: XCTestCase {
    func testMatchesIndexHtml() {
        for r in Reference.characters {
            XCTAssertEqual(Blob.hash(r.id.isEmpty ? r.handle : r.id), r.hash, "avHash \(r.handle)")
            let c = Blob(profileId: r.id, handle: r.handle, avatar: (r.blob != nil || r.tbg != nil) ? Avatar(blob: r.blob, tbg: r.tbg) : nil)
            XCTAssertEqual(c.colourway, r.colourway, "colourway \(r.handle)")
            XCTAssertEqual(c.getup, r.getup, "get-up \(r.handle)")
            XCTAssertEqual(c.box, r.box, "box \(r.handle)")
        }
    }
    func testEveryCharacterHasAPicture() {
        // the 48 pictures in icons/blob: eight colourways, the six kept get-ups
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../../icons/blob").standardized
        for c in 0..<Blob.colourways.count { for k in Blob.keep {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c\(c)-\(k).webp").path), "c\(c)-\(k).webp")
        } }
    }
}

final class NameFilterTests: XCTestCase {
    func testMatchesIndexHtml() {
        for r in Reference.names {
            XCTAssertEqual(NameFilter.willNotPost(r.text), r.post, "willNotPost(\(r.text))")
            XCTAssertEqual(NameFilter.willNotName(r.text), r.name, "willNotName(\(r.text))")
        }
    }
    func testHandles() {
        XCTAssertNil(NameFilter.handleProblem("jord"))
        XCTAssertNil(NameFilter.handleProblem("rue_42"))
        XCTAssertNotNil(NameFilter.handleProblem("J"))
        XCTAssertNotNil(NameFilter.handleProblem("has space"))
        XCTAssertEqual(NameFilter.handleProblem("fuckit"), NameFilter.refusal)
    }
}

final class ModelTests: XCTestCase {
    func testEntryFromSupabase() throws {
        let json = """
        [{"id":"7b0c","user_id":"u1","work_id":"film:603","rated_on":"2026-12-01","score":9,"note":"Yes.","loved":["the look"],
          "breakdown":null,"context":{"line":"There is no spoon."},"created_at":"2026-12-01 10:22:33.123456+00","room_only":false,
          "profiles":{"id":"u1","handle":"mo","bio":null,"avatar":{"blob":"2-3","tbg":1,"shape":"cube"}},
          "works":{"id":"film:603","kind":"film","title":"The Matrix","year":"1999","cover":"/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg","meta":{"genres":["Action"]},"credits":null,"updated_at":"x"},
          "reactions":[{"entry_id":"7b0c","user_id":"u2"}],
          "replies":[{"id":"r1","user_id":"u2","body":"Agreed","created_at":"2026-12-02T01:00:00+00:00","profiles":{"id":"u2","handle":"ali","avatar":null}}]}]
        """
        let es = try JSONDecoder().decode([Entry].self, from: Data(json.utf8))
        let e = try XCTUnwrap(es.first)
        XCTAssertEqual(Score.label(e.score), "4½★")
        XCTAssertEqual(e.line, "There is no spoon.")
        XCTAssertEqual(e.profile?.avatar?.blob, "2-3")
        XCTAssertEqual(e.work?.coverURL?.absoluteString, "https://image.tmdb.org/t/p/w342/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg")
        XCTAssertEqual(e.work?.genres, ["Action"])
        XCTAssertEqual(e.replies?.first?.profile?.handle, "ali")
        XCTAssertNotNil(Stamp.date(e.createdAt))
        XCTAssertNotNil(Stamp.date(e.replies?.first?.createdAt))
        XCTAssertNotNil(Stamp.date(e.ratedOn))
    }
    func testWorkKindFromIdWhenMissing() throws {
        let w = try JSONDecoder().decode(Work.self, from: Data(#"{"id":"book:OL1W","kind":"zine","title":"X","year":1999}"#.utf8))
        XCTAssertEqual(w.kind, .book)
        XCTAssertEqual(w.year, "1999")
    }
    func testBackdropOnlyFromTmdbOrIgdb() {
        var w = Work(id: "film:1", kind: .film, title: "Heat")
        w.meta = .object(["backdrop": .string("https://evil.example/x.jpg")])
        XCTAssertNil(w.backdropURL)
        w.meta = .object(["backdrop": .string("/abc.jpg")])
        XCTAssertEqual(w.backdropURL?.absoluteString, "https://image.tmdb.org/t/p/w780/abc.jpg")
    }
}

final class WorkerTests: XCTestCase {
    func testURLs() {
        let w = WorkerClient()
        XCTAssertEqual(w.tmdbURL("search/multi", ["query": "heat", "page": "1"]).absoluteString,
                       "https://rooms.jordandf1.workers.dev/3/search/multi?page=1&query=heat")
        XCTAssertEqual(w.openLibraryURL("/search.json", ["q": "dune"]).absoluteString, "https://rooms.jordandf1.workers.dev/ol/search.json?q=dune")
        XCTAssertEqual(w.seriesURL(openLibrary: "OL893415W").absoluteString, "https://rooms.jordandf1.workers.dev/wd/series?ol=OL893415W")
    }

    /// the worker turns away anything that doesn't name an origin it allows: every request
    /// must carry one, and it has to be one worker.js lets in
    func testEveryRequestNamesAnOriginTheWorkerAllows() throws {
        let r = WorkerClient().request(WorkerClient().tmdbURL("search/movie", ["query": "heat"]))
        XCTAssertEqual(r.value(forHTTPHeaderField: "Origin"), WorkerClient.origin)
        let js = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../../worker.js").standardized
        let worker = try String(contentsOf: js, encoding: .utf8)
        XCTAssertTrue(worker.contains("allowed.push(\"\(WorkerClient.origin)\")"), "worker.js no longer lets \(WorkerClient.origin) in")
    }
}

final class DemoTests: XCTestCase {
    var json: Data {
        get throws {
            let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
            return try Data(contentsOf: u)
        }
    }

    func testLoadsAndDressesEntries() throws {
        let d = try DemoData(json: json)
        let s = d.snapshot()
        XCTAssertEqual(s.me.handle, "jord")
        XCTAssertFalse(s.mine.isEmpty)
        XCTAssertTrue(s.mine.allSatisfy { $0.userId == s.me.id && $0.work != nil })
        XCTAssertTrue(s.feed.allSatisfy { $0.userId != s.me.id && $0.work != nil && $0.profile != nil })
        XCTAssertEqual(s.feed.first?.profile?.handle, "rue")  // the Aftersun note, a few hours ago
        XCTAssertEqual(s.upNext.count, 7)
        XCTAssertEqual(s.themeLists.count, 5)
        XCTAssertEqual(s.myNow?.work?.title, "The Leftovers")
        let heat = try XCTUnwrap(s.mine.first { $0.workId == "film:1" })
        XCTAssertEqual(heat.reactions?.count, 2)
        XCTAssertEqual(heat.replies?.first?.profile?.handle, "ali")
    }

    func testDatesMoveWithToday() throws {
        let d0 = try DemoData(json: json)
        let later = Date().addingTimeInterval(10 * 86400)
        let d10 = try DemoData(json: json, today: later)
        let a = try XCTUnwrap(d0.entries.first { $0.id == "e0" }), b = try XCTUnwrap(d10.entries.first { $0.id == "e0" })
        let gap = try XCTUnwrap(Stamp.date(b.ratedOn)).timeIntervalSince(try XCTUnwrap(Stamp.date(a.ratedOn)))
        XCTAssertEqual(gap / 86400, 10, accuracy: 0.05)
        let ca = try XCTUnwrap(Stamp.date(a.createdAt)), cb = try XCTUnwrap(Stamp.date(b.createdAt))
        XCTAssertEqual(cb.timeIntervalSince(ca) / 86400, 10, accuracy: 0.05)
    }
}
