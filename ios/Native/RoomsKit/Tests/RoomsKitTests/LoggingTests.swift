import XCTest
@testable import RoomsKit

private func json(_ s: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) }
private func demo() throws -> DemoService {
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
    return try DemoService(json: Data(contentsOf: u))
}

final class LoggingRuleTests: XCTestCase {
    func testAgreementMatchesIndexHtml() {
        for r in Reference.agreement { XCTAssertEqual(Agreement.of(r.scores), r.answer, "agreement(\(r.scores))") }
    }

    func testProgressMatchesIndexHtml() {
        for r in Reference.progress {
            var w = Work(id: "\(r.kind):1", kind: Kind(rawValue: r.kind)!, title: "x"); w.length = r.length
            let p = Progress.of(r.at, work: w)
            if r.none { XCTAssertNil(p, r.at); continue }
            XCTAssertEqual(p?.season, r.season, r.at); XCTAssertEqual(p?.episode, r.episode, r.at)
            XCTAssertEqual(p?.percent, r.percent, r.at); XCTAssertEqual(p?.page, r.page, r.at)
            XCTAssertEqual(p?.of, r.of, r.at); XCTAssertEqual(p?.next, r.next, r.at)
        }
    }

    func testPartIds() {
        let e = PartID("tv:1396:s4e7")
        XCTAssertEqual(e?.show, "tv:1396"); XCTAssertEqual(e?.season, 4); XCTAssertEqual(e?.episode, 7)
        XCTAssertEqual(e?.seasonId, "tv:1396:s4"); XCTAssertEqual(e?.parentId, "tv:1396:s4"); XCTAssertEqual(e?.name, "S4E7")
        let s = PartID("tv:1396:s12")
        XCTAssertEqual(s?.season, 12); XCTAssertNil(s?.episode); XCTAssertEqual(s?.parentId, "tv:1396"); XCTAssertEqual(s?.name, "Season 12")
        XCTAssertNil(PartID("tv:1396")); XCTAssertNil(PartID("film:1:s1")); XCTAssertNil(PartID("tv:1:sx"))
        XCTAssertEqual(PartID.showOf("tv:1:s2e3"), "tv:1"); XCTAssertEqual(PartID.showOf("tv:1"), "tv:1")
    }

    func testSpoilers() {
        XCTAssertEqual(Spoiler.toggleWhole("he dies"), "||he dies||")
        XCTAssertEqual(Spoiler.toggleWhole("  ||he dies|| "), "he dies")
        XCTAssertEqual(Spoiler.toggleWhole("  "), "  ")
        let r = Spoiler.runs("great until ||the end|| honestly")
        XCTAssertEqual(r.map(\.0), ["great until ", "the end", " honestly"]); XCTAssertEqual(r.map(\.1), [false, true, false])
        XCTAssertEqual(Spoiler.plain("a ||b||"), "a b")
    }

    func testDraftRefusesWhatWillNotPost() {
        XCTAssertNil(EntryDraft(workId: "film:1", ratedOn: "2026-12-17", score: 9, note: "Heat").problem)
        XCTAssertNotNil(EntryDraft(workId: "film:1", ratedOn: "2026-12-17", score: 9, note: "bastards").problem)
        XCTAssertNotNil(EntryDraft(workId: "film:1", ratedOn: "2026-12-17", score: 0).problem)
    }

    func testEntryRowSendsNullsSoEditsClear() throws {
        let d = EntryDraft(workId: "film:1", ratedOn: "2026-12-17", score: 9, note: "  ", loved: [], roomOnly: true)
        let o = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(EntryRow(draft: d, userId: "me")))
        XCTAssertEqual(o["note"], .null); XCTAssertEqual(o["loved"], .null); XCTAssertEqual(o["context"], .null)
        XCTAssertEqual(o["room_only"], .bool(true)); XCTAssertNil(o["private"]); XCTAssertEqual(o["score"]?.int, 9)
    }

    func testWorkRowParts() throws {
        var ep = Work(id: "tv:1:s1e2", kind: .tv, title: "The Detail")
        ep.length = 59
        let o = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(WorkRow(ep)))
        XCTAssertEqual(o["parent_id"]?.string, "tv:1:s1"); XCTAssertEqual(o["creator"]?.string, ""); XCTAssertNil(o["credits"])
        let show = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(WorkRow(Work(id: "tv:1", kind: .tv, title: "The Wire"))))
        XCTAssertNil(show["parent_id"])
    }

    func testPeopleOf() {
        var w = Work(id: "film:1", kind: .film, title: "Heat", creator: "Michael Mann")
        w.credits = json(#"{"director":"Michael Mann","composer":"Elliot Goldenthal","cast":"Al Pacino, Robert De Niro"}"#)
        let p = peopleOf(w)
        XCTAssertEqual(p.map(\.name), ["Michael Mann", "Elliot Goldenthal", "Al Pacino", "Robert De Niro"])
        XCTAssertEqual(p.first?.role, "director"); XCTAssertEqual(p.last?.role, "on screen")
    }
}

final class SourceTests: XCTestCase {
    func testFilmsPutTheExactTitleFirst() {
        let d = json(#"{"results":[{"id":2,"title":"Heat Wave","popularity":90,"release_date":"2010-01-01","poster_path":"/a.jpg"},{"id":949,"title":"Heat","popularity":40,"release_date":"1995-12-15"},{"id":3,"title":"White Heat","popularity":10,"release_date":""}]}"#)
        let f = Sources.films(d, term: "heat")
        XCTAssertEqual(f.map(\.id), ["film:949", "film:2", "film:3"])
        XCTAssertEqual(f[0].year, "1995"); XCTAssertEqual(f[0].release, "1995-12-15")
        XCTAssertEqual(f[1].cover, "https://image.tmdb.org/t/p/w342/a.jpg"); XCTAssertNil(f[2].release)
    }

    func testBooksAndGames() {
        let b = Sources.books(json(#"{"docs":[{"key":"/works/OL1W","title":"Dune","author_name":["Frank Herbert"],"first_publish_year":1965,"cover_i":42,"number_of_pages_median":412,"edition_count":300}]}"#), term: "dune")
        XCTAssertEqual(b.first?.id, "book:OL1W"); XCTAssertEqual(b.first?.creator, "Frank Herbert"); XCTAssertEqual(b.first?.year, "1965")
        XCTAssertEqual(b.first?.cover, "https://covers.openlibrary.org/b/id/42-M.jpg"); XCTAssertEqual(b.first?.length, 412)
        let g = Sources.games(json(#"[{"id":7,"name":"Outer Wilds","first_release_date":1559347200,"cover":{"image_id":"co1"},"involved_companies":[{"company":{"name":"Mobius Digital"}}]}]"#), term: "outer")
        XCTAssertEqual(g.first?.id, "game:7"); XCTAssertEqual(g.first?.year, "2019"); XCTAssertEqual(g.first?.creator, "Mobius Digital")
        XCTAssertEqual(g.first?.cover, "https://images.igdb.com/igdb/image/upload/t_cover_big/co1.jpg")
    }

    func testFilmDetail() {
        let d = json(#"{"runtime":170,"release_date":"1995-12-15","overview":"A thief.","backdrop_path":"/b.jpg","genres":[{"name":"Crime"}],"credits":{"crew":[{"job":"Director","name":"Michael Mann"},{"job":"Director of Photography","name":"Dante Spinotti"}],"cast":[{"name":"Al Pacino"},{"name":"Robert De Niro"}]}}"#)
        let w = Sources.filmDetail(d, over: Work(id: "film:949", kind: .film, title: "Heat"))
        XCTAssertEqual(w.creator, "Michael Mann"); XCTAssertEqual(w.length, 170); XCTAssertEqual(w.year, "1995")
        XCTAssertEqual(w.genres, ["Crime"]); XCTAssertEqual(w.overview, "A thief."); XCTAssertEqual(w.backdrop, "/b.jpg")
        XCTAssertEqual(w.credits?["dp"]?.string, "Dante Spinotti"); XCTAssertEqual(w.credits?["cast"]?.string, "Al Pacino, Robert De Niro")
        XCTAssertNil(w.credits?["editor"])
    }

    func testSeasonsAndEpisodes() {
        let s = Sources.seasons(json(#"{"seasons":[{"season_number":0,"name":"Specials"},{"season_number":1,"name":"Season 1","episode_count":13,"air_date":"2002-06-02"}]}"#), showId: "tv:1438")
        XCTAssertEqual(s.map(\.id), ["tv:1438:s1"]); XCTAssertEqual(s[0].parentId, "tv:1438"); XCTAssertEqual(s[0].length, 13)
        let e = Sources.episodes(json(#"{"episodes":[{"episode_number":1,"name":"The Target","runtime":62,"air_date":"2002-06-02"}]}"#), seasonId: "tv:1438:s1")
        XCTAssertEqual(e.first?.id, "tv:1438:s1e1"); XCTAssertEqual(e.first?.parentId, "tv:1438:s1"); XCTAssertEqual(e.first?.length, 62)
    }

    func testWatchFoldsRentAndBuy() {
        let w = Sources.watch(json(#"{"results":{"AU":{"link":"https://x.test/w","flatrate":[{"provider_name":"Stan","logo_path":"/s.png"}],"rent":[{"provider_name":"Apple TV"}],"buy":[{"provider_name":"Apple TV"},{"provider_name":"Google Play"}]}}}"#), region: "AU")
        XCTAssertEqual(w.included.map(\.name), ["Stan"]); XCTAssertEqual(w.paid.map(\.name), ["Apple TV", "Google Play"])
        XCTAssertEqual(w.included.first?.logo?.absoluteString, "https://image.tmdb.org/t/p/w92/s.png")
        XCTAssertTrue(Sources.watch(json(#"{"results":{}}"#), region: "AU").included.isEmpty)
    }

    func testPersonWorksPrefersWhatTheyDirected() {
        let cr = json(#"{"crew":[{"job":"Director","id":949,"title":"Heat","release_date":"1995-12-15","media_type":"movie"},{"job":"Director","id":1538,"title":"Collateral","release_date":"2004-08-06","media_type":"movie"},{"job":"Writer","id":5,"title":"X","release_date":"2020-01-01","media_type":"movie"}],"cast":[{"id":9,"title":"Cameo","media_type":"movie"}]}"#)
        let p = Sources.personWorks(cr, name: "Michael Mann", kinds: [.film, .tv])
        XCTAssertEqual(p?.label, "Directed by Michael Mann"); XCTAssertEqual(p?.hits.map(\.id), ["film:1538", "film:949"])
        XCTAssertNil(Sources.personWorks(cr, name: "Michael Mann", kinds: [.book]))
        XCTAssertTrue(Sources.named("Michael Mann", asked: "michael mann")); XCTAssertFalse(Sources.named("Michael Manning", asked: "mann"))
    }

    func testBookSeriesFromWikidata() {
        let d = json(#"{"results":{"bindings":[{"series":{"value":"s1"},"seriesLabel":{"value":"Dune series"},"part":{"value":"p2"},"partLabel":{"value":"Dune Messiah"},"ord":{"value":"2"},"date":{"value":"1969-01-01"},"ol":{"value":"OL2W"}},{"series":{"value":"s1"},"seriesLabel":{"value":"Dune series"},"part":{"value":"p1"},"partLabel":{"value":"Dune"},"ord":{"value":"1"},"date":{"value":"1965-08-01"}},{"series":{"value":"s1"},"part":{"value":"p3"},"partLabel":{"value":"Q123"}}]}}"#)
        let s = Sources.bookSeries(d, work: Work(id: "book:OL1W", kind: .book, title: "Dune"))
        XCTAssertEqual(s?.name, "Dune"); XCTAssertEqual(s?.parts.map(\.title), ["Dune", "Dune Messiah"])
        XCTAssertEqual(s?.parts.map(\.id), ["book:OL1W", "book:OL2W"])
    }

    func testGameSeriesTakesTheSmallestSensibleGroup() {
        let g = json(#"[{"collections":[{"name":"Big","games":[{"id":1,"name":"A","first_release_date":1},{"id":2,"name":"B","first_release_date":2},{"id":3,"name":"C","first_release_date":3}]}],"franchises":[{"name":"Small","games":[{"id":2,"name":"B","first_release_date":2},{"id":1,"name":"A","first_release_date":1},{"id":4,"name":"Port","first_release_date":5,"version_parent":1}]}]}]"#)
        let s = Sources.gameSeries(g)
        XCTAssertEqual(s?.name, "Small"); XCTAssertEqual(s?.parts.map(\.id), ["game:1", "game:2"])
    }
}

final class DemoWriteTests: XCTestCase {
    func testLogAnUnloggedFilm() async throws {
        let s = try demo()
        let before = try await s.snapshot(for: s.data.me)
        XCTAssertFalse(before.logged("film:4")); XCTAssertTrue(before.inUpNext("film:4"))
        let draft = EntryDraft(workId: "film:4", ratedOn: Stamp.today(), score: 8, note: "Pacino ||shouts||", loved: ["the acting"])
        let e = try await s.save(draft, userId: "me", editId: nil)
        XCTAssertEqual(e.work?.title, "The Insider"); XCTAssertEqual(e.profile?.handle, "jord")
        try await s.setUpNext("film:4", on: false, userId: "me", listId: before.upNextListId)
        let after = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(after.myEntry("film:4")?.score, 8); XCTAssertEqual(after.mine.first?.workId, "film:4")
        XCTAssertFalse(after.inUpNext("film:4"))
        // edit, then delete
        var d2 = draft; d2.score = 9; d2.note = nil
        let e2 = try await s.save(d2, userId: "me", editId: e.id)
        XCTAssertEqual(e2.id, e.id); XCTAssertNil(e2.note)
        try await s.deleteEntry(id: e.id)
        let gone = try await s.snapshot(for: s.data.me)
        XCTAssertFalse(gone.logged("film:4"))
    }

    func testRefusesAWordThatWillNotPost() async throws {
        let s = try demo()
        do { _ = try await s.save(EntryDraft(workId: "film:4", ratedOn: "2026-12-17", score: 8, note: "bastards"), userId: "me", editId: nil); XCTFail() }
        catch { XCTAssertEqual((error as? RoomsError)?.errorDescription, "That word doesn't go up here. Say it another way.") }
    }

    func testWatchingAndTicks() async throws {
        let s = try demo()
        let snap = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(snap.myNow("tv:2")?.at, "S1 E6")
        let started = snap.myNow("tv:2")?.startedOn
        try await s.startNow("tv:2", at: "S1 E7", userId: "me", started: true)
        var now = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(now.myNow("tv:2")?.at, "S1 E7"); XCTAssertEqual(now.myNow("tv:2")?.startedOn, started)
        try await s.stopNow("tv:2", userId: "me")
        let stopped = try await s.snapshot(for: s.data.me); XCTAssertNil(stopped.myNow("tv:2"))

        XCTAssertEqual(now.seen, ["tv:1:s1e1", "tv:1:s1e2"])
        try await s.setSeen("tv:1:s1e3", on: true, userId: "me")
        try await s.setSeen("tv:1:s1e1", on: false, userId: "me")
        now = try await s.snapshot(for: s.data.me)
        XCTAssertEqual(now.seen, ["tv:1:s1e2", "tv:1:s1e3"])
    }

    func testDemoCatalog() async throws {
        let c = try demo().catalog
        let r = await c.search("mann", kinds: Kind.allCases)
        XCTAssertTrue(r.hits.isEmpty); XCTAssertEqual(r.person?.label, "Directed by Michael Mann"); XCTAssertGreaterThan(r.person?.hits.count ?? 0, 4)
        let h = await c.search("heat", kinds: [.film])
        XCTAssertEqual(h.hits.first?.id, "film:1")
        let books = await c.search("heat", kinds: [.book]); XCTAssertTrue(books.hits.isEmpty)
        let seasons = await c.seasons(showId: "tv:1"); XCTAssertEqual(seasons.map(\.id), ["tv:1:s1"])
        let eps = await c.episodes(seasonId: "tv:1:s1"); XCTAssertEqual(eps.map(\.id), ["tv:1:s1e1", "tv:1:s1e2", "tv:1:s1e3", "tv:1:s1e4"])
        let watch = await c.watch(Work(id: "film:4", kind: .film, title: ""), region: "AU"); XCTAssertEqual(watch?.included.map(\.name), ["Stan", "Prime Video"])
        let dune = try demo().data.works.first { $0.id == "book:1" }!
        let series = await c.series(dune); XCTAssertEqual(series?.parts.count, 6)
        let like = await c.similar(dune); XCTAssertFalse(like.isEmpty)
    }

    func testPartsKeptOutOfYourJournal() async throws {
        let s = try demo()
        _ = try await s.ensureWork(Work(id: "tv:1:s1e3", kind: .tv, title: "The Buys"), parents: [])
        _ = try await s.save(EntryDraft(workId: "tv:1:s1e3", ratedOn: Stamp.today(), score: 9), userId: "me", editId: nil)
        let snap = try await s.snapshot(for: s.data.me)
        XCTAssertFalse(snap.mine.contains { $0.workId == "tv:1:s1e3" })
        XCTAssertEqual(snap.myEntry("tv:1:s1e3")?.score, 9)
    }
}
