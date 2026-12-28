import XCTest
@testable import RoomsKit

private func demo() throws -> DemoService {
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Rooms/Resources/demo.json").standardized
    return try DemoService(json: Data(contentsOf: u))
}

private func entry(_ id: String, _ work: String, _ score: Int, on: String = "2026-12-01") -> Entry {
    Entry(id: id, userId: "me", workId: work, ratedOn: on, score: score)
}

final class LibraryTests: XCTestCase {
    func testFreshTagOnUpNext() {
        let show = Work(id: "tv:9", kind: .tv, title: "Show")
        XCTAssertEqual(FreshTag.of(show, lastAir: "2026-12-16", today: "2026-12-18"), "New episode")
        XCTAssertNil(FreshTag.of(show, lastAir: "2026-12-01", today: "2026-12-18"))
        XCTAssertNil(FreshTag.of(show, lastAir: "2026-12-20", today: "2026-12-18"))   // still to come
        var film = Work(id: "film:9", kind: .film, title: "Film"); film.release = "2026-12-10"
        XCTAssertEqual(FreshTag.of(film, lastAir: nil, today: "2026-12-18"), "Out now")
        film.release = "2026-11-01"
        XCTAssertNil(FreshTag.of(film, lastAir: nil, today: "2026-12-18"))
        XCTAssertEqual(FreshTag.days(from: "2026-12-31", to: "2027-01-02T09:00:00Z"), 2)
    }

    func testSeedIsByScoreThenNewest() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        s.mine = [entry("1", "film:1", 8, on: "2026-01-01"), entry("2", "film:2", 10), entry("3", "film:3", 8, on: "2026-06-01"), entry("4", "book:1", 9)]
        XCTAssertEqual(Rank.seed(s, kind: .film), ["film:2", "film:3", "film:1"])
    }

    func testShowsFromPartsStandInAtTheirAverage() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: ["tv:9": Work(id: "tv:9", kind: .tv, title: "X")])
        s.myParts = [entry("1", "tv:9:s1", 8), entry("2", "tv:9:s2e1", 6), entry("3", "tv:9:s2e2", 10)]
        XCTAssertEqual(Rank.derivedScore(s.myParts, showId: "tv:9"), 8)
        XCTAssertEqual(Rank.seed(s, kind: .tv), ["tv:9"])
        XCTAssertEqual(Rank.scoreOf(s, "tv:9"), 8)
    }

    func testInsertOnlyAsksAboutTheSameStars() async {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        s.mine = [entry("a", "film:1", 10), entry("b", "film:2", 8), entry("c", "film:3", 8), entry("d", "film:4", 8), entry("e", "film:5", 4), entry("n", "film:9", 8)]
        let order = ["film:1", "film:2", "film:3", "film:4", "film:5"]
        var asked: [String] = []
        // better than all three at four stars
        let up = await Rank.insert("film:9", into: order, in: s) { _, b in asked.append(b); return .first }
        XCTAssertEqual(up, ["film:1", "film:9", "film:2", "film:3", "film:4", "film:5"])
        XCTAssertEqual(asked, ["film:3", "film:2"])
        // worse than all of them
        let down = await Rank.insert("film:9", into: order, in: s) { _, _ in .second }
        XCTAssertEqual(down, ["film:1", "film:2", "film:3", "film:4", "film:9", "film:5"])
        // skipped: placed by its stars, after the others at four stars
        let skip = await Rank.insert("film:9", into: order, in: s) { _, _ in .skip }
        XCTAssertEqual(skip, ["film:1", "film:2", "film:3", "film:4", "film:9", "film:5"])
        let stop = await Rank.insert("film:9", into: order, in: s) { _, _ in .stop }
        XCTAssertNil(stop)
        // nothing at the same stars: no questions
        s.mine.append(entry("x", "film:8", 6))
        var any = false
        let quiet = await Rank.insert("film:8", into: order, in: s) { _, _ in any = true; return .first }
        XCTAssertFalse(any)
        XCTAssertEqual(quiet, ["film:1", "film:2", "film:3", "film:4", "film:8", "film:5"])
    }

    func testRerateMovesItToItsNewStars() async {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        // it was a 2 at the bottom; now it's a 9
        s.mine = [entry("a", "film:1", 10), entry("b", "film:2", 9), entry("c", "film:3", 6), entry("d", "film:4", 9)]
        let order = ["film:1", "film:2", "film:3", "film:4"]
        var asked: [String] = []
        let up = await Rank.insert("film:4", into: order, in: s) { _, b in asked.append(b); return .first }
        XCTAssertEqual(asked, ["film:2"], "only the other 4½ is asked about")
        XCTAssertEqual(up, ["film:1", "film:4", "film:2", "film:3"])
        // swiped away: placed by its stars all the same
        let bySTars = await Rank.insert("film:4", into: order, in: s) { _, _ in .skip }
        XCTAssertEqual(bySTars, ["film:1", "film:2", "film:4", "film:3"])
    }

    func testSharpenAsksClosestFirstAndNeverTwice() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        s.mine = [entry("a", "film:1", 10), entry("b", "film:2", 6), entry("c", "film:3", 6), entry("d", "film:4", 2)]
        let order = ["film:1", "film:2", "film:3", "film:4"]
        XCTAssertEqual(Rank.sharpenNext(order, asked: [], in: s), 1)
        XCTAssertEqual(Rank.sharpenNext(order, asked: [Rank.pairKey("film:3", "film:2")], in: s), 0)
    }

    func testDemoRankedAndWrites() async throws {
        let d = try demo()
        var s = d.data.snapshot()
        let first = Library.ranked(s, kind: .film)
        XCTAssertTrue(first.placed.isEmpty)
        XCTAssertFalse(first.unplaced.isEmpty)
        let id = try await d.saveRank(.film, items: first.unplaced, userId: s.me.id, listId: nil)
        s = d.data.snapshot()
        XCTAssertEqual(Library.savedOrder(s, kind: .film)?.listId, id)
        XCTAssertEqual(Library.ranked(s, kind: .film).placed, first.unplaced)
        XCTAssertTrue(Library.ranked(s, kind: .film).unplaced.isEmpty)
    }

    func testUpNextOrderAndArranging() async throws {
        let d = try demo()
        var s = d.data.snapshot()
        let today = Stamp.today()
        let rows = Library.upNext(s, today: today)
        XCTAssertEqual(rows.first?.id, "tv:2")   // what you're on comes first
        let soonAt = rows.firstIndex { ($0.release ?? "") > today } ?? rows.count
        XCTAssertTrue(rows[soonAt...].allSatisfy { ($0.release ?? "") > today })
        let flipped = Array(rows.filter { s.inUpNext($0.id) }.reversed())
        try await d.arrangeUpNext(listId: s.upNextListId!, order: flipped.map(\.id))
        s = d.data.snapshot()
        XCTAssertEqual(Array(Library.upNext(s, today: today).prefix(flipped.count)).map(\.id), flipped.map(\.id))
    }

    func testJournalByMonth() throws {
        let s = try demo().data.snapshot()
        let months = Library.journal(s, kind: nil)
        XCTAssertEqual(months.flatMap(\.entries).count, (s.mine + s.myParts).filter { $0.context?["before"]?.bool != true }.count)
        XCTAssertEqual(months.map(\.id), months.map(\.id).sorted(by: >))
        XCTAssertTrue(Library.journal(s, kind: .book).flatMap(\.entries).allSatisfy { $0.workId.hasPrefix("book:") })
        XCTAssertEqual(Library.journal(s, kind: nil, query: "heat").flatMap(\.entries).first?.workId, "film:1")
    }

    func testWhatYouAddAfterMovingGoesOnTop() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        for i in 1...4 { s.works["film:\(i)"] = Work(id: "film:\(i)", kind: .film, title: "\(i)") }
        s.upNext = [ListItem(listId: "l", workId: "film:1", addedAt: "2026-12-01", position: 1), ListItem(listId: "l", workId: "film:2", addedAt: "2026-12-02", position: 0),
                    ListItem(listId: "l", workId: "film:3", addedAt: "2026-12-03"), ListItem(listId: "l", workId: "film:4", addedAt: "2026-12-04")]
        XCTAssertEqual(Library.arranged(s).map(\.workId), ["film:4", "film:3", "film:2", "film:1"])
    }

    func testUpNextFiltersOnlyOfferWhatsThere() {
        var soon = Work(id: "film:2", kind: .film, title: "B"); soon.release = "2027-01-29"
        let rows = [Work(id: "film:1", kind: .film, title: "A"), soon, Work(id: "book:1", kind: .book, title: "C")]
        let got = Library.filters(rows, today: "2026-12-22", onMine: { $0 == "film:1" })
        XCTAssertEqual(got.map { $0.filter }, [.out, .kind(.film), .kind(.book), .mine, .soon])
        XCTAssertEqual(got.map { $0.n }, [2, 2, 1, 1, 1])
        XCTAssertTrue(Library.filters([], today: "2026-12-22").isEmpty)
    }

    func testJournalHasSeasonsAndGathersEpisodes() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"), works: ["tv:9": Work(id: "tv:9", kind: .tv, title: "Show")])
        s.mine = [entry("a", "film:1", 8, on: "2026-12-05")]
        s.myParts = [entry("b", "tv:9:s1", 9, on: "2026-12-20"), entry("c", "tv:9:s2e1", 6, on: "2026-12-10"), entry("d", "tv:9:s2e2", 10, on: "2026-12-11"),
                     entry("e", "tv:9:s2e3", 8, on: "2026-11-30")]
        let months = Library.journal(s, kind: nil)
        XCTAssertEqual(months.map(\.id), ["2026-12", "2026-11"])
        XCTAssertEqual(months[0].logs.map(\.part), ["Season 1", "2 episodes of S2", nil])
        XCTAssertEqual(months[0].logs[1].score, 8)
        XCTAssertEqual(months[0].logs[1].workId, "tv:9")
        XCTAssertEqual(months[1].logs.map(\.part), ["S2 E3"])
        XCTAssertEqual(Library.journal(s, kind: .tv, query: "show").flatMap(\.logs).count, 3)
    }

    func testTheYearsBarsCountWhatYouFinished() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        var gave = entry("b", "film:2", 4, on: "2026-12-09"); gave.context = .object(["done": .string("Dropped it")])
        var before = entry("c", "film:3", 10, on: "2024-12-09"); before.context = .object(["before": .bool(true)])
        s.mine = [entry("a", "film:1", 7, on: "2026-12-02"), gave, before, entry("d", "book:1", 7, on: "2026-03-02"), entry("e", "film:4", 7, on: "2025-03-02")]
        XCTAssertEqual(Library.years(s), ["2026", "2025"])
        let y = Library.bars(s, year: "2026")
        XCTAssertEqual(y.months, [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(y.total, 2)
        XCTAssertEqual(Library.bars(s, year: "2026", kind: .film).total, 1)
        // the year's list and the bars agree about which year
        XCTAssertEqual(Library.journal(s, kind: nil, year: "2025").flatMap(\.entries).map(\.id), ["e"])
    }

    func testDraggingARowPutsItThereAndClosesUpTheRest() {
        let order = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(Library.moved(order, "e", to: 1), ["a", "e", "b", "c", "d"])
        XCTAssertEqual(Library.moved(order, "a", to: 3), ["b", "c", "d", "a", "e"])
        XCTAssertEqual(Library.moved(order, "a", to: 99), ["b", "c", "d", "e", "a"])
        XCTAssertEqual(Library.moved(order, "nope", to: 0), order)
        // half a row over is the next place
        XCTAssertEqual(Library.slot(top: 0, row: 76, count: 5), 0)
        XCTAssertEqual(Library.slot(top: 37, row: 76, count: 5), 0)
        XCTAssertEqual(Library.slot(top: 39, row: 76, count: 5), 1)
        XCTAssertEqual(Library.slot(top: -200, row: 76, count: 5), 0)
        XCTAssertEqual(Library.slot(top: 9000, row: 76, count: 5), 4)
    }

    func testScoresAllAtOnceMatchOneAtATime() throws {
        let s = try demo().data.snapshot()
        let all = Rank.scores(s)
        for e in s.mine { XCTAssertEqual(all[e.workId], Rank.scoreOf(s, e.workId)) }
    }

    func testTheirScoresReadPastTheFeed() {
        var s = Snapshot(me: Profile(id: "me", handle: "me"))
        func theirs(_ id: String, _ who: String, _ score: Int, _ on: String) -> Entry { Entry(id: id, userId: who, workId: "film:1", ratedOn: on, score: score) }
        s.taste = [theirs("1", "rue", 4, "2025-01-01"), theirs("2", "mo", 8, "2025-02-01")]
        s.feed = [theirs("3", "rue", 9, "2026-01-01")]
        XCTAssertEqual(Library.theirScores(s)["film:1"]?.map(\.score), [9, 8])
    }

    func testSharedLinks() {
        XCTAssertEqual(SharedLink.read(url: "https://www.themoviedb.org/movie/949-heat", text: "", title: ""), .work(id: "film:949", kind: .film))
        XCTAssertEqual(SharedLink.read(url: "https://letterboxd.com/film/past-lives/", text: "", title: ""), .search("past lives", kind: .film))
        XCTAssertEqual(SharedLink.read(url: "https://letterboxd.com/film/dune-2021/", text: "", title: ""), .search("dune", kind: .film))
        XCTAssertEqual(SharedLink.read(url: "", text: "Watch Slow Horses on Apple TV+", title: ""), .search("Slow Horses", kind: nil))
        XCTAssertEqual(SharedLink.read(url: "https://x.co/a", text: "I loved “The Bear” so much", title: ""), .search("The Bear", kind: nil))
        XCTAssertNil(SharedLink.read(url: "", text: " ", title: ""))
    }
}

final class PeopleTests: XCTestCase {
    private func e(_ u: String, _ w: String, _ s: Int, _ d: String = "2026-01-01") -> Entry {
        Entry(id: u + w + d, userId: u, workId: w, ratedOn: d, score: s)
    }

    func testMatchRatesAndMeet() {
        let mine = [e("me", "film:1", 9), e("me", "film:2", 4), e("me", "film:3", 8), e("me", "film:4", 2)]
        let theirs = [e("u", "film:1", 9), e("u", "film:2", 3), e("u", "film:3", 8), e("u", "film:4", 8), e("u", "film:5", 10)]
        XCTAssertNil(People.match(mine: Array(mine.prefix(2)), theirs: theirs))
        let m = People.match(mine: mine, theirs: theirs)
        XCTAssertNotNil(m)
        XCTAssert((0...99).contains(m!))
        let r = People.rates(theirs)!
        XCTAssertEqual(r.count, 5)
        XCTAssertEqual(r.mode, 8)
        XCTAssertEqual(r.bins.reduce(0, +), 5)
        let meet = People.meet(mine: mine, theirs: theirs)
        XCTAssertEqual(meet.map(\.label), ["Agree most", "Disagree most", "They loved, you haven't"])
        XCTAssertEqual(meet[0].workId, "film:1")
        XCTAssertEqual(meet[1].workId, "film:4")
        XCTAssertEqual(meet[2].workId, "film:5")
        XCTAssertEqual(People.desk(theirs), "Film critic")
        XCTAssertEqual(People.desk(Array(theirs.prefix(2))), "Cub reporter")
    }

    func testDemoProfileFollowBlock() async throws {
        let demo = try demo()
        let me = demo.data.me
        let page = try await demo.profilePage(id: "u-mo")
        XCTAssertEqual(page.profile.id, "u-mo")
        XCTAssertFalse(page.entries.isEmpty)
        XCTAssert(page.entries.allSatisfy { $0.userId == "u-mo" })
        try await demo.setFollow("u-pip", on: true, userId: me.id)
        XCTAssert(People.following(demo.data.snapshot(), "u-pip"))
        try await demo.block("u-pip", userId: me.id)
        XCTAssertFalse(People.following(demo.data.snapshot(), "u-pip"))
        XCTAssertFalse(demo.data.snapshot().feed.contains { $0.userId == "u-pip" })
        let blocked = try await demo.blocked(userId: me.id)
        XCTAssertEqual(blocked.map(\.id), ["u-pip"])
        try await demo.unblock("u-pip", userId: me.id)
        let none = try await demo.blocked(userId: me.id)
        XCTAssert(none.isEmpty)
        let saved = try await demo.updateProfile(userId: me.id, handle: "jordy", bio: "hi", avatar: Avatar(blob: "2-3", tbg: 1, auto: false))
        XCTAssertEqual(saved.handle, "jordy")
        XCTAssertEqual(saved.avatar?.blob, "2-3")
        do { _ = try await demo.updateProfile(userId: me.id, handle: "mo", bio: nil, avatar: nil); XCTFail() } catch {}
        do { _ = try await demo.updateProfile(userId: me.id, handle: "No Spaces", bio: nil, avatar: nil); XCTFail() } catch {}
    }
}

final class RoomsTests: XCTestCase {
    func testDemoRoomsAndFindPeople() async throws {
        let demo = try demo()
        let before = demo.data.snapshot().rooms.count
        let r = try await demo.createRoom(name: "Sunday club")
        XCTAssertEqual(demo.data.snapshot().rooms.count, before + 1)
        XCTAssert(demo.data.snapshot().members(of: r.id) == [demo.data.me.id])
        try await demo.leaveRoom(r.id)
        XCTAssertEqual(demo.data.snapshot().rooms.count, before)
        do { _ = try await demo.joinRoom(code: r.code ?? ""); XCTFail("closed when the last one left") } catch {}
        do { _ = try await demo.createRoom(name: "  "); XCTFail() } catch {}
        let found = try await demo.findPeople("@mo")
        XCTAssertEqual(found.first?.handle, "mo")
        XCTAssertFalse(found.contains { $0.id == demo.data.me.id })
        let none = try await demo.findPeople("m")
        XCTAssert(none.isEmpty)
    }
}

final class NotesTests: XCTestCase {
    func testDemoBellHasFollowsAndFaces() throws {
        let s = try demo().data.snapshot()
        let ns = Notes.list(s)
        XCTAssert(ns.contains { $0.kind == .follow && $0.personId == "u-mo" })
        XCTAssert(ns.contains { $0.kind == .react && $0.personId == "u-rue" })
        XCTAssertEqual(ns.map(\.at), ns.map(\.at).sorted(by: >))
        XCTAssertEqual(Set(ns.map(\.id)).count, ns.count)
        let n = Note(kind: .upNext, id: "u1", at: "", personId: "u-mo", workId: "film:1", score: 9)
        XCTAssertEqual(Notes.line(n, title: "Heat"), "finished Heat, which is on your Up next · 4½★")
        XCTAssertEqual(Notes.fresh(ns, since: "9999").count, 0)
    }

    func testThingsFinishedTogetherShareARow() {
        func n(_ id: String, _ who: String, _ w: String, _ at: String) -> Note { Note(kind: .upNext, id: id, at: at, personId: who, workId: w, score: 8) }
        let ns = [n("1", "mo", "film:1", "2026-12-20T10:00:00Z"), n("2", "ali", "film:1", "2026-12-20T09:00:00Z"),
                  n("3", "mo", "film:2", "2026-12-19T20:00:00Z"), n("4", "mo", "film:3", "2026-12-15T20:00:00Z")]
        let t = Notes.together(ns)
        XCTAssertEqual(t.map(\.id), ["1", "2", "4"])
        XCTAssertEqual(t[0].others, ["film:2"])
        XCTAssertEqual(Notes.line(t[0], title: "Heat", other: "Thief"), "finished Heat and Thief, both on your Up next")
        XCTAssertEqual(Notes.line(t[2], title: "Ali"), "finished Ali, which is on your Up next · 4★")
    }
}

final class UpNextMoreTests: XCTestCase {
    func testDemoThisWeekOnTVAndSeriesNext() async throws {
        let d = try demo()
        let s = d.data.snapshot()
        let today = Stamp.today()
        let shows = TVWeek.shows(s, today: today)
        var pairs: [(Work, Airing)] = []
        for w in shows { if let a = await d.catalog.airing(w) { pairs.append((w, a)) } }
        let rows = TVWeek.near(pairs, today: today)
        XCTAssertEqual(rows.first?.work.title, "Slow Horses")
        XCTAssertEqual(rows.first.map { TVWeek.label($0.episode) }, "S5 E3 · Hello Goodbye")
        XCTAssertEqual(rows.first?.gap, -1)
        XCTAssertEqual(TVWeek.label(Airing.Episode(season: 1, number: 2, air: "", name: "Episode 2")), "S1 E2")

        var known: [String: Series] = [:]
        for w in SeriesNext.recent(s) { if let sr = await d.catalog.series(w) { known[w.id] = sr } }
        let next = SeriesNext.rows(s, known: known)
        XCTAssertEqual(next.first?.part.title, "Dune Messiah")
        XCTAssertEqual(next.first.map { "\($0.n) of \($0.of)" }, "2 of 6")
    }
}

final class GaveUpTests: XCTestCase {
    func testWhatYouGaveUpOnIsntFollowed() {
        let gone: JSONValue = .object(["done": .string("Dropped it")])
        var s = Snapshot(me: Profile(id: "me", handle: "me"),
                         works: ["tv:1": Work(id: "tv:1", kind: .tv, title: "Kept"), "tv:2": Work(id: "tv:2", kind: .tv, title: "Dropped"),
                                 "book:1": Work(id: "book:1", kind: .book, title: "One"), "book:2": Work(id: "book:2", kind: .book, title: "Two")])
        var dropped = Entry(id: "b", userId: "me", workId: "tv:2", ratedOn: "2026-12-02", score: 3); dropped.context = gone
        s.mine = [Entry(id: "a", userId: "me", workId: "tv:1", ratedOn: "2026-12-01", score: 8), dropped]
        XCTAssertEqual(TVWeek.shows(s, today: "2026-12-22").map(\.id), ["tv:1"])
        // the first liked, the second put down: the third isn't suggested
        var two = Entry(id: "d", userId: "me", workId: "book:2", ratedOn: "2026-12-05", score: 3)
        let known = ["book:1": Series(name: "S", parts: [.init(id: "book:1", title: "One"), .init(id: "book:2", title: "Two"), .init(id: "book:3", title: "Three")])]
        s.mine = [two, Entry(id: "c", userId: "me", workId: "book:1", ratedOn: "2026-12-01", score: 9)]
        XCTAssertEqual(SeriesNext.rows(s, known: known).map(\.part.title), ["Three"])
        two.context = gone; s.mine[0] = two
        XCTAssertTrue(SeriesNext.rows(s, known: known).isEmpty)
    }
}

final class ServicesTests: XCTestCase {
    func testMatchingAndArrivals() throws {
        XCTAssertEqual(Services.key("Disney Plus"), "disney")
        XCTAssertEqual(Services.key("Amazon Prime Video"), "prime")
        XCTAssertEqual(Services.key("HBO Max"), "max")
        XCTAssertEqual(Services.key("Netflix basic with Ads"), "netflix")
        XCTAssertNil(Services.key("Paramount Plus Apple TV Channel"))
        XCTAssertNil(Services.key("Kanopy"))
        XCTAssertEqual(Services.keys(["Stan", "Prime Video", "Stan"]), ["stan", "prime"])
        XCTAssertEqual(Services.arrived(before: [], now: ["netflix"], mine: ["netflix", "stan"]), ["netflix"])
        XCTAssertEqual(Services.arrived(before: nil, now: ["netflix"], mine: ["netflix"]), [])
        XCTAssertEqual(Services.arrived(before: ["stan"], now: ["stan", "prime"], mine: ["stan"]), [])
        let d = try demo().data
        XCTAssertEqual(d.services, ["netflix", "stan"])
        XCTAssertEqual(Services.arrived(before: d.providersBefore["film:2"], now: Services.keys(d.providers["film:2"] ?? []), mine: d.services), ["netflix"])
        // where things streamed before is kept as names; only Thief is new on one of yours
        let before = d.providersBefore.mapValues { Services.keys($0) }
        let news = d.providers.keys.sorted().filter { !Services.arrived(before: before[$0], now: Services.keys(d.providers[$0] ?? []), mine: d.services).isEmpty }
        XCTAssertEqual(news, ["film:2"])
        XCTAssertEqual(Services.line("Thief", "netflix"), "Thief is now on Netflix")
    }
}

final class NextStepTests: XCTestCase {
    func testNextStepMovesYouOn() {
        XCTAssertEqual(NextStep.after("S1 E6", kind: "tv"), NextStep(label: "Watched E7", at: "S1 E7"))
        XCTAssertEqual(NextStep.after(nil, kind: "tv"), NextStep(label: "Watched E1", at: "S1 E1"))
        XCTAssertEqual(NextStep.after("p. 120 of 502", kind: "book"), NextStep(label: "+10 pages", at: "p. 130 of 502"))
        XCTAssertEqual(NextStep.after("498 of 502", kind: "book")?.at, "p. 502 of 502")
        XCTAssertNil(NextStep.after("502 of 502", kind: "book"))
        XCTAssertNil(NextStep.after("40%", kind: "film"))
    }

    func testSixteenHeadsRoundTrip() {
        for h in 0..<16 {
            let b = Blob.of(head: h)
            XCTAssertEqual(b.head, h)
            // saved the way saveCharacter saves it, read back the way a profile is read
            let back = Blob(profileId: "x", handle: "x", avatar: Avatar(blob: "\(b.colourway)-\(b.getup)", tbg: 0, auto: false))
            XCTAssertEqual(back.head, h)
        }
        XCTAssertEqual(Blob.heads.count, Blob.defaultInks.count)
        XCTAssertEqual(Blob.heads.count, Blob.eyeLines.count)
    }

    func testInkSavesAndFallsBack() {
        // an ink you picked comes back as tbg 10-13
        for ink in 0..<4 {
            let b = Blob.of(head: 5, ink: ink)
            let back = Blob(profileId: "x", handle: "x", avatar: Avatar(blob: "\(b.colourway)-\(b.getup)", tbg: b.inkTbg, auto: false))
            XCTAssertEqual(back.head, 5); XCTAssertEqual(back.ink, ink)
        }
        // an old box colour, or nothing, gives the ink the head was drawn in
        let old = Blob(profileId: "x", handle: "x", avatar: Avatar(blob: Blob.of(head: 2).colourway.description + "-" + Blob.of(head: 2).getup.description, tbg: 3, auto: false))
        XCTAssertEqual(old.ink, Blob.defaultInks[2])
        XCTAssertEqual(Blob.of(head: 7).ink, Blob.defaultInks[7])
    }
}
