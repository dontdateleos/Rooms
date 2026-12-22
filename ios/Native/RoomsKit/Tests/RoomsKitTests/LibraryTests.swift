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
        XCTAssertFalse(Library.headline(rows, kind: nil, in: s, today: today).isEmpty)
    }

    func testJournalByMonth() throws {
        let s = try demo().data.snapshot()
        let months = Library.journal(s, kind: nil)
        XCTAssertEqual(months.flatMap(\.entries).count, s.mine.filter { !PartID.isPart($0.workId) && $0.context?["before"]?.bool != true }.count)
        XCTAssertEqual(months.map(\.id), months.map(\.id).sorted(by: >))
        XCTAssertTrue(Library.journal(s, kind: .book).flatMap(\.entries).allSatisfy { $0.workId.hasPrefix("book:") })
        XCTAssertEqual(Library.journal(s, kind: nil, query: "heat").flatMap(\.entries).first?.workId, "film:1")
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

final class EyesTests: XCTestCase {
    func testEveryCharacterOnOfferCanBlink() {
        for c in 0..<Blob.colourways.count {
            for k in Blob.keep {
                let e = Eyes.of(Blob(colourway: c, getup: k, box: 0))
                XCTAssertNotNil(e, "c\(c)-\(k)")
                XCTAssertEqual(e?.spots.count, 2)
                XCTAssertTrue(e?.lid.hasPrefix("#") ?? false)
            }
        }
        let e = Eyes.of(Blob(colourway: 0, getup: 0, box: 0))
        XCTAssertEqual(e?.spots.first, Eyes.Spot(x: 54.8, y: 60.5, rx: 5.3, ry: 8.3))
    }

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
