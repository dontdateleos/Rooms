import XCTest
@testable import RoomsKit

final class CreatorsTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) }

    func testADirectorsPageIsWhatTheyDirectedAndCreatedNewestFirst() {
        let cr = json("""
        {"crew":[
          {"id":1,"media_type":"movie","job":"Director","title":"Heat","release_date":"1995-12-15","poster_path":"/h.jpg"},
          {"id":1,"media_type":"movie","job":"Writer","title":"Heat","release_date":"1995-12-15"},
          {"id":2,"media_type":"movie","job":"Director","title":"Collateral","release_date":"2004-08-06"},
          {"id":3,"media_type":"tv","job":"Creator","name":"Crime Story","first_air_date":"1986-09-18"},
          {"id":4,"media_type":"movie","job":"Producer","title":"Something","release_date":"2010-01-01"}
        ]}
        """)
        let ws = Creators.screen(cr, name: "Michael Mann")
        XCTAssertEqual(ws.map(\.id), ["film:2", "film:1", "tv:3"])
        XCTAssertEqual(ws[1].cover, "https://image.tmdb.org/t/p/w342/h.jpg")
        // a writer with nothing directed falls back to what they wrote
        let writer = json(#"{"crew":[{"id":9,"media_type":"movie","job":"Screenplay","title":"Script","release_date":"2001-01-01"}]}"#)
        XCTAssertEqual(Creators.screen(writer, name: "X").map(\.id), ["film:9"])
    }

    func testAnAuthorsBooksAreTheirsOnlyOncePerTitle() {
        let d = json("""
        {"docs":[
          {"key":"/works/OL1W","title":"Dune","author_name":["Frank Herbert"],"first_publish_year":1965,"cover_i":7},
          {"key":"/works/OL2W","title":"Dune","author_name":["Frank Herbert"],"first_publish_year":1990},
          {"key":"/works/OL3W","title":"Dune Messiah","author_name":["Frank Herbert"],"first_publish_year":1969},
          {"key":"/works/OL4W","title":"Dune Guide","author_name":["Someone Else"],"first_publish_year":2000}
        ]}
        """)
        let ws = Creators.books(d, name: "Frank Herbert")
        XCTAssertEqual(ws.map(\.id), ["book:OL3W", "book:OL1W"])
        XCTAssertEqual(ws[1].year, "1965")
    }

    func testTheTallyCountsWhatsOutAndWhatYouveHad() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        s.mine = [Entry(id: "a", userId: "me", workId: "film:1", ratedOn: "2026-01-01", score: 9)]
        var soon = Work(id: "film:3", kind: .film, title: "Soon"); soon.release = "2027-05-01"
        let ws = [Work(id: "film:1", kind: .film, title: "Heat", year: "1995"), Work(id: "film:2", kind: .film, title: "Thief", year: "1981"), soon]
        let t = Creators.tally(ws, snap: s, today: "2026-12-20")
        XCTAssertEqual(t.seen, 1)
        XCTAssertEqual(t.out, 2)
    }
}
