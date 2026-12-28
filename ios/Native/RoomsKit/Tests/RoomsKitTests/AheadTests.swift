import XCTest
@testable import RoomsKit

final class AheadTests: XCTestCase {
    private func entry(_ u: String, _ w: String, stopped: String? = nil) -> Entry {
        var e = Entry(id: u + w, userId: u, workId: w, ratedOn: "2026-12-01", score: 9, note: "What an ending.")
        if let stopped { e.context = .object(["done": .string("Walked out"), "stopped": .string(stopped)]) }
        return e
    }
    private func snap(_ at: String?, on: String = "tv:2", kind: Kind = .tv) -> Snapshot {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"), works: [on: Work(id: on, kind: kind, title: "It")])
        s.nows = [Now(userId: "me", workId: on, at: at, work: s.works[on])]
        return s
    }

    func testLaterPartsWaitAndEarlierOnesDont() {
        let s = snap("S1 E6")
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2:s2"), s), Ahead.Held(about: "Season 2", you: "You're at S1 E6."))
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2:s1e7"), s)?.about, "S1 E7")
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1e6"), s))
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1e2"), s))
        // the season you're in the middle of, and the show as a whole
        XCTAssertNotNil(Ahead.held(entry("mo", "tv:2:s1"), s))
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2"), s)?.about, "the whole show")
    }

    func testASeasonIsFinishedAtItsLastEpisode() {
        var s = snap("S1 E10")
        XCTAssertNotNil(Ahead.held(entry("mo", "tv:2:s1"), s), "how long the season is isn't known")
        var season = Work(id: "tv:2:s1", kind: .tv, title: "Season 1"); season.length = 10
        s.works[season.id] = season
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1"), s))
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1"), snap("S2 E1")))
    }

    func testTicksAndScoresCountAsGettingThere() {
        var s = snap(nil)
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2:s1e1"), s)?.you, "You've only just started.")
        s.seen = ["tv:2:s1e1", "tv:2:s1e2", "tv:20:s4e1"]
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1e2"), s))
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2:s1e3"), s)?.you, "You're at S1 E2.")
        s.nows = []; s.seen = []
        s.myParts = [entry("me", "tv:2:s1")]
        XCTAssertEqual(Ahead.held(entry("mo", "tv:2:s2"), s)?.you, "You've finished season 1.")
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s1"), s))
    }

    func testNotStartedAndAlreadyLoggedShowEverything() {
        var s = snap("S1 E6")
        XCTAssertNil(Ahead.held(entry("me", "tv:2:s2"), s), "your own")
        s.mine = [entry("me", "tv:2")]
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s2"), s), "you've finished it, and this is a rewatch")
        s.mine = []; s.nows = []
        XCTAssertNil(Ahead.held(entry("mo", "tv:2:s2"), s), "you haven't begun")
        XCTAssertNil(Ahead.held(entry("mo", "film:9"), s))
    }

    func testASeasonIsNamedByItsShow() {
        let s = snap("S1 E6")
        XCTAssertEqual(s.named(Work(id: "tv:2:s2", kind: .tv, title: "Season 2")), "It · Season 2")
        XCTAssertEqual(s.named(Work(id: "tv:2:s2e4", kind: .tv, title: "Orange Sticker")), "It · S2 E4")
        XCTAssertEqual(s.named(Work(id: "tv:9:s2", kind: .tv, title: "Season 2")), "Season 2", "a show we don't have")
        XCTAssertEqual(s.named(s.works["tv:2"]), "It")
    }

    func testBooksAndGames() {
        let b = snap("p. 120 of 496", on: "book:2", kind: .book)
        XCTAssertEqual(Ahead.held(entry("ali", "book:2"), b), Ahead.Held(about: "the whole book", you: "You're on page 120."))
        XCTAssertNil(Ahead.held(entry("ali", "book:2", stopped: "p. 60 of 496"), b), "they stopped before where you are")
        XCTAssertNotNil(Ahead.held(entry("ali", "book:2", stopped: "p. 300 of 496"), b))
        XCTAssertEqual(Ahead.held(entry("ali", "game:2"), snap("40%", on: "game:2", kind: .game))?.you, "You're 40% through.")
        XCTAssertEqual(Ahead.held(entry("ali", "film:2"), snap(nil, on: "film:2", kind: .film))?.you, "You're partway through.")
    }

    func testANotificationLeavesTheWordsOutWhenAMateIsPartway() {
        var s = snap("S1 E6")
        s.roomMembers = [RoomMember(roomId: "r1", userId: "me"), RoomMember(roomId: "r1", userId: "mo")]
        XCTAssertFalse(Ahead.someoneIsOn("tv:2", in: "r1", s), "only you are")
        s.nows.append(Now(userId: "mo", workId: "tv:2", at: "S2 E1"))
        XCTAssertTrue(Ahead.someoneIsOn("tv:2", in: "r1", s))
        XCTAssertFalse(Ahead.someoneIsOn("tv:2", in: "r2", s))
    }
}

final class OutDayTests: XCTestCase {
    func testOnlyWhatsStillToComeSoonestFirst() {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"))
        func w(_ id: String, _ t: String, _ out: String?) -> ListItem {
            var x = Work(id: id, kind: .film, title: t); x.release = out; return ListItem(listId: "L", workId: id, work: x)
        }
        s.upNext = [w("film:1", "Later", "2027-03-01"), w("film:2", "Today", "2026-12-28"), w("film:3", "Soon", "2027-01-02"), w("film:4", "No date", nil), w("film:5", "Year only", "2027")]
        XCTAssertEqual(OutDay.coming(s, today: "2026-12-28").map(\.title), ["Soon", "Later"])
        // moved: the newer date wins
        XCTAssertEqual(OutDay.coming(s, today: "2026-12-28", dates: ["film:3": "2027-06-01"]).map(\.title), ["Later", "Soon"])
    }
}

final class FindableTests: XCTestCase {
    func testEachTitleOnceAndPrivateScoresStayPrivate() {
        var s = Snapshot(me: Profile(id: "me", handle: "jord"))
        func w(_ n: Int) -> Work { Work(id: "film:\(n)", kind: .film, title: "Film \(n)", year: "1995") }
        s.nows = [Now(userId: "me", workId: "film:1", work: w(1)), Now(userId: "mo", workId: "film:9", work: w(9))]
        s.upNext = [ListItem(listId: "L", workId: "film:1", work: w(1)), ListItem(listId: "L", workId: "film:2", work: w(2))]
        var a = Entry(id: "a", userId: "me", workId: "film:3", ratedOn: "2026-12-01", score: 9); a.work = w(3)
        var b = Entry(id: "b", userId: "me", workId: "film:4", ratedOn: "2026-12-01", score: 9); b.work = w(4); b.private = true
        s.mine = [a, b]
        let all = Findable.all(s)
        XCTAssertEqual(all.map(\.line), ["Film · 1995 · on the go", "Film · 1995 · on your Up next", "Film · 1995 · you gave it 4½★", "Film · 1995 · in your log"])
        XCTAssertEqual(Findable.next(s).map(\.id), ["film:1", "film:2"])
        XCTAssertEqual(Findable(token: all[2].token), all[2])
        XCTAssertNil(Findable(token: "film:1"))
    }
}

final class RoomWantsTests: XCTestCase {
    func testNamesAndWhatAReelCanStopOn() throws {
        let json = #"{"on":true,"sharers":["me","mo"],"wants":[{"work_id":"film:1","who":["me","mo"],"work":{"id":"film:1","kind":"film","title":"Heat","length":170}},{"work_id":"film:2","who":["mo","rue"],"work":{"id":"film:2","kind":"film","title":"Later","release":"2027-05-01"}}]}"#
        let w = try JSONDecoder().decode(RoomWants.self, from: Data(json.utf8))
        var s = Snapshot(me: Profile(id: "me", handle: "jord"), people: ["mo": Profile(id: "mo", handle: "mo"), "rue": Profile(id: "rue", handle: "rue")])
        XCTAssertEqual(w.names(w.wants[0], s), "mo and you")
        XCTAssertEqual(w.names(w.wants[1], s), "mo and rue")
        XCTAssertEqual(w.reel(s, today: "2026-12-28").map(\.id), ["film:1"], "not one that isn't out")
        XCTAssertEqual(w.reel(s, time: .short, today: "2026-12-28"), [])
        s.nows = [Now(userId: "me", workId: "film:1")]
        XCTAssertEqual(w.reel(s, today: "2026-12-28"), [], "not one you're on")
    }

    func testAMissingWorkOrMemberIsStillReadable() {
        XCTAssertEqual(RoomWants().wants, [])
        XCTAssertFalse(Ping.logged(Work(id: "tv:2", kind: .tv, title: "The Leftovers"), score: 9, note: "That finale.", by: "mo", room: "r1", quiet: true).body.contains("finale"))
    }
}
