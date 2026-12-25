import XCTest
@testable import RoomsKit

final class ImporterTests: XCTestCase {
    func testLetterboxdRatings() {
        let csv = "Date,Name,Year,Letterboxd URI,Rating\r\n2024-03-02,Aftersun,2022,https://boxd.it/a,4.5\r\n"
            + "2024-03-05,\"Crouching Tiger, Hidden Dragon\",2000,https://boxd.it/b,3\r\n2024-04-01,Heat,1995,https://boxd.it/c,\r\n"
        let r = Importer.read(csv)
        XCTAssertEqual(r.kind, .film)
        XCTAssertEqual(r.items.map(\.title), ["Aftersun", "Crouching Tiger, Hidden Dragon", "Heat"])
        XCTAssertEqual(r.items[0].score, 9)
        XCTAssertEqual(r.items[0].day, "2024-03-02")
        XCTAssertEqual(r.items[1].score, 6)
        XCTAssertEqual(r.items[1].year, "2000")
        XCTAssertNil(r.items[2].score)
        XCTAssertEqual(Importer.plan(r.items[2], shelve: true), .upNext)
        XCTAssertEqual(Importer.plan(r.items[2], shelve: false), .leftOut)
        XCTAssertEqual(Importer.plan(r.items[0], shelve: false), .log(9))
    }

    func testGoodreadsIsBooks() {
        let csv = "Book Id,Title,Author,My Rating,Date Read,Original Publication Year\n1,Dune,Frank Herbert,5,2023/01/04,1965\n2,\"Say \"\"Nothing\"\"\",Patrick Radden Keefe,0,,2018\n"
        let r = Importer.read(csv)
        XCTAssertEqual(r.kind, .book)
        XCTAssertEqual(r.items[0].author, "Frank Herbert")
        XCTAssertEqual(r.items[0].score, 10)
        XCTAssertEqual(r.items[0].day, "2023-01-04", "Goodreads writes the date with slashes: it keeps its day")
        XCTAssertEqual(r.items[1].title, "Say \"Nothing\"")
        XCTAssertNil(r.items[1].rating, "0 is Goodreads for not rated")
    }

    func testTVTimeKeepsEachShowOnce() {
        let csv = "tv_show_name,episode_season_number,episode_number,created_at\nSlow Horses,1,1,2024-01-01 20:00\nSlow Horses,1,2,2024-01-02 20:00\nThe Wire,1,1,2023-05-01\n"
        let r = Importer.read(csv)
        XCTAssertEqual(r.kind, .tv)
        XCTAssertEqual(r.items.count, 2)
        XCTAssertEqual(r.items[0].date, "2024-01-02", "the later row wins")
        XCTAssertEqual(Importer.plan(r.items[0], shelve: true), .watching)
        XCTAssertEqual(Importer.plan(r.items[0], shelve: false), .leftOut)
    }

    func testSteamAndNoTitle() {
        XCTAssertEqual(Importer.read("name,hours\nOuter Wilds,22\n").kind, .game)
        XCTAssertTrue(Importer.read("foo,bar\n1,2\n").items.isEmpty)
        XCTAssertTrue(Importer.read("").items.isEmpty)
    }

    func testTrakt() {
        let json = """
        [{"rated_at":"2024-02-01T10:00:00.000Z","rating":8,"type":"movie","movie":{"title":"Heat","year":1995,"ids":{"tmdb":949}}},
         {"last_watched_at":"2024-03-01T10:00:00.000Z","plays":3,"movie":{"title":"Heat","year":1995,"ids":{"tmdb":949}}},
         {"watched_at":"2024-01-01T10:00:00.000Z","show":{"title":"The Wire","year":2002,"ids":{"tmdb":1438}},"episode":{"season":1,"number":1}},
         {"rating":10,"show":{"title":"The Wire","year":2002,"ids":{"tmdb":1438}},"episode":{"season":1,"number":2}}]
        """
        let r = Importer.read(json)
        XCTAssertNil(r.kind, "films and shows both")
        XCTAssertEqual(r.items.count, 2)
        let heat = r.items[0]
        XCTAssertEqual(heat.id, "film:949")
        XCTAssertEqual(heat.score, 8)
        XCTAssertEqual(heat.date, "2024-03-01")
        let wire = r.items[1]
        XCTAssertEqual(wire.kind, .tv)
        XCTAssertNil(wire.rating, "an episode's rating isn't the show's")
        XCTAssertTrue(wire.watched)
        XCTAssertEqual(Importer.plan(wire, shelve: true), .leftOut, "seen, never rated: nothing to log")
        XCTAssertEqual(Importer.read("{\"ratings\":[]}").items, [])
        XCTAssertTrue(Importer.read("[not json").items.isEmpty)
    }

    func testPickPrefersTheYear() {
        let a = Work(id: "film:1", kind: .film, title: "The Thing", year: "2011")
        let b = Work(id: "film:2", kind: .film, title: "The Thing", year: "1982")
        XCTAssertEqual(Importer.pick([a, b], for: ImportItem(title: "The Thing", year: "1982"))?.id, "film:2")
        XCTAssertEqual(Importer.pick([a, b], for: ImportItem(title: "The Thing"))?.id, "film:1")
        XCTAssertEqual(Importer.pick([a], for: ImportItem(title: "The Thing", year: "1990"))?.id, "film:1")
        XCTAssertNil(Importer.pick([], for: ImportItem(title: "x")))
    }

    /// Letterboxd's diary has the day you logged it and the day you watched it
    func testADiaryKeepsTheDayYouWatched() {
        let r = Importer.read("Date,Name,Year,Letterboxd URI,Rating,Rewatch,Tags,Watched Date\n2024-03-09,Heat,1995,https://boxd.it/a,5,,,2024-03-02\n2024-03-10,Ali,2001,https://boxd.it/b,,,,2024-03-10\n")
        XCTAssertEqual(r.items[0].day, "2024-03-02")
        XCTAssertEqual(Importer.plan(r.items[1], shelve: true), .leftOut, "seen, not rated: it isn't up next")
    }

    func testWatchedIsntWatchlist() {
        let csv = "Date,Name,Year,Letterboxd URI\n2024-03-09,Heat,1995,https://boxd.it/a\n"
        XCTAssertEqual(Importer.plan(Importer.read(csv, file: "watched.csv").items[0], shelve: true), .leftOut)
        XCTAssertEqual(Importer.plan(Importer.read(csv, file: "watchlist.csv").items[0], shelve: true), .upNext)
    }

    func testGoodreadsShelves() {
        let r = Importer.read("""
        Title,Author,My Rating,Date Read,Exclusive Shelf
        "Leviathan Wakes (The Expanse, #1)",James S.A. Corey,0,,to-read
        Dune,Frank Herbert,0,2023/01/04,read
        Piranesi,Susanna Clarke,0,,currently-reading
        Trust,Hernan Diaz,4,2023/02/04,read
        """)
        XCTAssertEqual(r.items[0].title, "Leviathan Wakes")
        XCTAssertEqual(r.items.map { Importer.plan($0, shelve: true) }, [.upNext, .leftOut, .watching, .log(8)])
    }

    func testMatchWontGuess() {
        func film(_ id: String, _ t: String, _ y: String) -> Work { Work(id: id, kind: .film, title: t, year: y) }
        let things = [film("film:1", "The Thing", "2011"), film("film:2", "The Thing", "1982")]
        func m(_ hits: [Work], _ t: String, _ y: String = "") -> String? { Importer.match(hits, for: ImportItem(title: t, year: y), kind: .film)?.id }
        XCTAssertEqual(m(things, "The Thing", "1982"), "film:2")
        XCTAssertEqual(m(things, "The Thing", "1983"), "film:2", "festivals and releases differ by a year")
        XCTAssertNil(m(things, "The Thing", "1951"))
        XCTAssertNil(m([film("film:3", "Titanic", "1997")], "It"))
        XCTAssertEqual(m([film("film:4", "It Chapter Two", "2019"), film("film:5", "It", "2017")], "It"), "film:5")
        XCTAssertEqual(m([film("film:6", "Amélie", "2001")], "Amelie", "2001"), "film:6")
        XCTAssertNil(m([], "x"))
        let a = Work(id: "book:1", kind: .book, title: "Trust", year: "1997", creator: "Cindy Milstein")
        let b = Work(id: "book:2", kind: .book, title: "Trust", year: "2022", creator: "Hernan Diaz")
        let x = ImportItem(title: "Trust", year: "2023", author: "Hernan Diaz")
        XCTAssertEqual(Importer.match([a, b], for: x, kind: .book)?.id, "book:2")
    }

    func testDaysFromEachFile() {
        XCTAssertEqual(Importer.dayOf("2024-01-06"), "2024-01-06")
        XCTAssertEqual(Importer.dayOf("2024-01-06T21:14:00Z"), "2024-01-06")
        XCTAssertEqual(Importer.dayOf("2024/01/06"), "2024-01-06")
        XCTAssertEqual(Importer.dayOf("1/6/2024"), "2024-01-06")
        XCTAssertEqual(Importer.dayOf("25/12/2023"), "2023-12-25")
        XCTAssertEqual(Importer.dayOf(""), "")
        XCTAssertEqual(Importer.dayOf("someday"), "")
        let r = Importer.read("Title,Author,My Rating,Date Read\nPiranesi,Susanna Clarke,5,2023/11/02\n")
        XCTAssertEqual(r.items.first?.day, "2023-11-02")
    }
}
