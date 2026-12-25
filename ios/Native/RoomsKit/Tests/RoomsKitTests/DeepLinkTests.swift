import XCTest
@testable import RoomsKit

final class DeepLinkTests: XCTestCase {
    func testLinksFromTheWorkerAndTheSchemeBothLand() {
        XCTAssertEqual(DeepLink.parse(URL(string: "https://rooms.jordandf1.workers.dev/i/pit42x/Rooms/?by=jord&av=1-2-3")!), .join("PIT42X"))
        XCTAssertEqual(DeepLink.parse(URL(string: "printrun://join/PIT42X")!), .join("PIT42X"))
        XCTAssertEqual(DeepLink.parse(URL(string: "https://rooms.jordandf1.workers.dev/u/Rue")!), .person("rue"))
        XCTAssertEqual(DeepLink.parse(URL(string: "https://rooms.jordandf1.workers.dev/w/film:949/Rooms/?t=Heat")!), .work("film:949"))
        XCTAssertEqual(DeepLink.parse(URL(string: "printrun://work/book:OL1W")!), .work("book:OL1W"))
    }

    func testARunsLinkComesBackAsTheRun() {
        let id = "0b6f2c1e-1111-4222-8333-444455556666"
        XCTAssertEqual(DeepLink.link(run: id)?.absoluteString, "https://rooms.jordandf1.workers.dev/s/\(id)/Rooms/")
        XCTAssertEqual(DeepLink.link(run: id).flatMap(DeepLink.parse), .run(id))
        XCTAssertEqual(DeepLink.parse(URL(string: "printrun://run/\(id)")!), .run(id))
    }

    func testATappedNotificationGoesWhereItsAbout() {
        func go(_ s: String) -> DeepLink? { DeepLink.notified(s).flatMap(DeepLink.parse) }
        XCTAssertEqual(go("/Rooms/#work=film%3A949"), .work("film:949"))
        XCTAssertEqual(go("/Rooms/#room=0b6f2c1e-1111&sec=play"), .room("0b6f2c1e-1111"))
        XCTAssertEqual(go("/Rooms/#bell"), .bell)
        XCTAssertEqual(go("./#year"), .year)
        XCTAssertEqual(go("./#wrapped"), .year, "last December's, still sitting on a phone")
        XCTAssertNil(go("./#clues"))
        XCTAssertNil(go(""))
        XCTAssertNil(DeepLink.parse(URL(string: "https://rooms.jordandf1.workers.dev/room/abc")!), "only notifications go to a room")
    }

    func testWhatARoomIsToldWhenYouLogSomething() {
        let w = Work(id: "film:949", kind: .film, title: "Heat")
        let p = Ping.logged(w, score: 9, note: "The diner. ||He dies||", by: "mo", room: "r1")
        XCTAssertEqual(p.title, "mo watched Heat")
        XCTAssertTrue(p.body.hasPrefix("★★★★½ · “The diner."))
        XCTAssertFalse(p.body.contains("He dies"), "a spoiler never goes in a notification")
        XCTAssertEqual(Ping.logged(w, score: 8, note: nil, by: "mo", room: "r1").body, "★★★★")
        XCTAssertEqual(DeepLink.notified(p.url).flatMap(DeepLink.parse), .room("r1"))
    }

    func testAnythingElseIsLeftAlone() {
        XCTAssertNil(DeepLink.parse(URL(string: "https://example.com/i/PIT42X")!))
        XCTAssertNil(DeepLink.parse(URL(string: "https://rooms.jordandf1.workers.dev/3/movie/1")!))
        XCTAssertNil(DeepLink.parse(URL(string: "printrun://join/x")!))
        XCTAssertNil(DeepLink.parse(URL(string: "printrun://work/nope")!))
    }

    func testATitlesLinkCarriesItsNameAndCover() {
        let w = Work(id: "film:949", kind: .film, title: "Heat", cover: "https://image.tmdb.org/t/p/w342/h.jpg")
        let u = DeepLink.link(work: w, by: "jord")!.absoluteString
        XCTAssertTrue(u.hasPrefix("https://rooms.jordandf1.workers.dev/w/film:949/Rooms/?t=Heat"))
        XCTAssertTrue(u.contains("by=jord"))
        XCTAssertEqual(DeepLink.parse(DeepLink.link(work: w)!), .work("film:949"))
    }
}
