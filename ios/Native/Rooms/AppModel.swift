import SwiftUI
import Observation
import RoomsKit

/// The app's state: who's signed in and what the tabs show.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case starting
        case signedOut
        /// signed in, no handle yet
        case claim(userId: String)
        case ready
    }

    let launch: Launch
    let service: RoomsService
    /// your streaming services and what's arrived on them
    let services: ServiceWatch
    var phase: Phase = .starting
    var snapshot: Snapshot?
    /// the Everyone feed's posts, fetched when you open it
    var everyone: [Entry] = []
    enum Fetch { case idle, busy, failed, done }
    var everyoneIs = Fetch.idle
    /// logs further down each feed than the snapshot goes, by room ("" is Friends), and which
    /// feeds have been read to the bottom
    var older: [String: [Entry]] = [:]
    var feedEnds: Set<String> = []
    /// each room's last two months in full, for its awards
    var monthLogs: [String: [Entry]] = [:]
    /// runs opened from a page, a link or a search that the snapshot doesn't carry
    @ObservationIgnored var outsideRuns: [String] = []
    /// naming a new run, from the button beside the tab's title
    var makingRun = false
    /// popular this week, beyond your people; asked again after twelve hours
    var popular: [Work] = []
    /// what nearly everyone's seen, for search's "Seen any of these?"
    var famous: [Work] = []
    /// coming out in the next four months; asked again after twelve hours
    var soon: [OutSoon.Item] = []
    @ObservationIgnored var soonAt: Date?
    @ObservationIgnored var popularAt: Date?
    var tab: Tab = .home
    var loadError: String?
    /// the sheet that search and title pages live in
    var front: Front?
    /// the log sheet, over the front sheet
    var logging: LogTarget?
    /// a sheet the next title page opens over itself (CI's shots)
    var titleOpen: TitleSheet?
    /// a link that came before you'd signed in, followed once you have
    @ObservationIgnored var heldLink: DeepLink?
    /// an invite tapped in a chat, waiting on Join
    var invite: InviteOffer?
    var toast: Toast?
    /// a round number of logs just reached (100, 250, 500…)
    var milestone: Milestone?
    /// a poster on its way to Library once the sheets are down
    var flight: Work?
    /// the undo for a log the sheet made quietly (LogSheet shows its own Undo)
    var quietUndo: (@MainActor () async -> Bool)?
    /// counts posters that have landed on Library, so its tab can pop and show +1
    var landed = 0
    /// Rooms' own lists' titles, found once and kept on the phone (rsHits)
    var curatedFound: [String: Work] = CuratedStore.load()
    /// what Home's "Finished it?" was told not yet about, and when (P.staleSnooze)
    var snoozed: [String: Double] = [:]
    /// what you're on that Home's row was told to hide, and when (a week)
    var nowHidden: [String: Double] = UserDefaults.standard.dictionary(forKey: "nowHidden") as? [String: Double] ?? [:]
    /// words to search for, from something shared to Rooms
    var searchPrefill: String?
    /// a count tapped on your page: the Journal opens on that kind
    var journalAsk: Kind?
    /// search was opened from Feed's find-people button
    var peopleSearch = false
    /// "Which do you like more?", while Ranked is asking
    var ranking: RankAsk?
    /// the character picker, over You
    var picking = false
    /// the year in review that's open, and the slide it opened on (CI's shots)
    var yearStory: String?
    var yearStoryAt: YearStoryView.Slide.Name?
    /// when you last opened the bell; what came after it counts on the bell (P.noteSeen)
    var noteMark: String = UserDefaults.standard.string(forKey: "noteSeen") ?? ""
    /// when you last opened the Feed: your people's logs after it light the dot on the Feed tab
    var feedMark: Date = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "feedSeen"))
    /// what your AI sent that's waiting on Home, and the titles found for them
    var picks: [AIPick] = []
    var pickWorks: [String: Work] = [:]
    /// posts about a part you haven't reached that you asked to see anyway
    var shownAhead = Set(UserDefaults.standard.stringArray(forKey: "shownAhead") ?? [])
    /// what the phone says about telling you when something's out
    var canTell = CanTell.unknown
    /// logs you've reacted to or answered that the snapshot doesn't hold, by id
    var opened: [String: Entry] = [:]
    /// loads are numbered as they start: one that comes back after a newer one is let go, and so
    /// is one that began before you signed out
    @ObservationIgnored private var loads = 0
    @ObservationIgnored private var newest = 0
    @ObservationIgnored private var visit = 0
    /// when the last load that worked began
    @ObservationIgnored private(set) var loadedAt: Date?
    /// logs made with no signal, waiting to go
    let outbox: Outbox
    @ObservationIgnored var sending = false
    /// the last thing the widget was given, so it isn't redrawn for nothing
    @ObservationIgnored var lastWidget: Data?

    init(launch: Launch) {
        self.launch = launch
        outbox = Outbox(keep: !launch.demo)
        if launch.demo, let url = Bundle.main.url(forResource: "demo", withExtension: "json"),
           let data = try? Data(contentsOf: url), let demo = try? DemoService(json: data) {
            service = demo
        } else {
            service = SupabaseService()
        }
        services = ServiceWatch(demo: (service as? DemoService)?.data)
        // CI's screenshots: nobody blinks or hops mid-shot
        if launch.screen != nil { Life.shared.still = true }
        if launch.demo && ProcessInfo.processInfo.arguments.contains("-drawn") { StoreShots.drawn = true }
        // so each shot of the room's offer finds it unanswered
        if launch.screen == .hear { UserDefaults.standard.removeObject(forKey: "hearAnswered") }
        // the year card's only in CI's own shot of it, whatever month the shots are taken in
        if launch.demo { UserDefaults.standard.set(launch.screen == .yearcard ? "" : Review.storyYear(today: Stamp.today()) ?? "", forKey: HomeYearCard.key) }
        switch launch.screen {
        case .feed, .feedroom, .hear, .room, .roomwants, .roomwantsask, .ahead, .newroom, .awards, .awardsall, .everyone, .shareyear, .roomsymbol, .roompeople:
            tab = .feed
            // the demo's room is The Pit (r1); the plain feed shot is Friends
            UserDefaults.standard.set(launch.screen == .everyone ? "everyone" : launch.screen == .feed || launch.screen == .newroom || launch.screen == .ahead ? "" : "r1", forKey: "feedRoom")
        case .lists, .newlist: tab = .lists
        case .homenow, .homebook:
            // the ask is put off, so Home leads with what you're on
            UserDefaults.standard.set(["tv:2": Date().timeIntervalSince1970], forKey: "staleSnooze")
        case .home, .foryou, .popular, .tonight, .month, .soon: UserDefaults.standard.removeObject(forKey: "staleSnooze")
        case .invite: StartState.previewAlone = true
        case .feedalone:
            FeedTab.previewAlone = true; tab = .feed
            UserDefaults.standard.set("", forKey: "feedRoom")
        case .start: StartState.preview = StartState(logs: 1, friend: false)
        case .library, .journal, .journallist, .ranked, .rankedpaper, .rankask, .rankask2, .upnextmore, .toplace, .rankdrag, .journalfind:
            tab = .library
            let shelf: [Launch.Screen: String] = [.library: "Up next", .upnextmore: "Up next", .journal: "Journal", .journallist: "Journal", .journalfind: "Journal"]
            UserDefaults.standard.set(shelf[launch.screen!] ?? "Ranked", forKey: "shelf")
            UserDefaults.standard.set(launch.screen != .journallist, forKey: "journalGrid")
            UserDefaults.standard.set("film", forKey: "rankKind")
            UserDefaults.standard.removeObject(forKey: "sharpened.film")
        default: break
        }
        // a download left behind if the app closed while you were choosing where it goes
        SavedFile.clear()
        outbox.cameBack = { [weak self] in Task { await self?.backOnline() } }
        snoozed = UserDefaults.standard.dictionary(forKey: "staleSnooze") as? [String: Double] ?? [:]
        // the bell starts from the moment you first arrive, not with a pile of history; the
        // demo starts three days back so it has news
        if launch.demo { noteMark = Stamp.iso(Date().addingTimeInterval(-3 * 86400)) }
        else if noteMark.isEmpty { noteMark = Stamp.iso(Date()); UserDefaults.standard.set(noteMark, forKey: "noteSeen") }
        // the Feed likewise; the demo's starts a day and a half back, so the dot and the line show
        if launch.demo { feedMark = Date().addingTimeInterval(-6 * 3600) }
        else if UserDefaults.standard.object(forKey: "feedSeen") == nil { feedSeen() }
    }

    var notes: [Note] { snapshot.map { Notes.list($0) } ?? [] }
    var freshNotes: Int { Notes.fresh(notes, since: noteMark).count }
    /// marked seen on open, not on close: you have seen them
    func notesSeen() {
        noteMark = Stamp.iso(Date())
        UserDefaults.standard.set(noteMark, forKey: "noteSeen")
    }

    /// the Feed tab's dot: something from your people since you last looked
    var feedDot: Bool {
        guard let s = snapshot else { return false }
        // only the newest is read, so the bar costs nothing to draw
        let yours = s.friendIds
        guard let at = s.feed.lazy.filter({ yours.contains($0.userId) && !Feed.quiet($0) }).compactMap(\.createdAt).max() else { return false }
        return (Stamp.date(at) ?? .distantPast) > feedMark
    }
    func feedSeen() {
        feedMark = Date()
        UserDefaults.standard.set(feedMark.timeIntervalSince1970, forKey: "feedSeen")
    }

    /// the screens CI photographs that open over the tabs
    func openLaunchScreen() {
        guard let screen = launch.screen, let snap = snapshot else { return }
        func work(_ id: String) -> Work? { snap.work(id) }
        // the log sheet goes up once the title's sheet is up
        func later(_ t: LogTarget) {
            Task { @MainActor in try? await Task.sleep(for: .seconds(1)); self.logging = t }
        }
        func entry(_ id: String) -> Entry? { snap.feed.first { $0.id == id } ?? snap.mine.first { $0.id == id } }
        switch screen {
        case .search, .searchideas, .seenany: front = .search
        case .spin, .spinlanded: front = .spin
        case .findpeople: searchPrefill = "cas"; front = .search
        case .bell:
            Task { @MainActor in
                // someone's answered your newest log
                if let e = snap.mine.first(where: { $0.note != nil }) ?? snap.mine.first {
                    _ = try? await self.service.reply(entryId: e.id, body: "Right? That last twenty minutes.", userId: "u-mo")
                    await self.load()
                }
                self.front = .notes
            }
        // mo's words on The Leftovers' second season, while you're at S1 E6
        case .ahead, .aheadentry:
            Task { @MainActor in
                await self.seedAhead()
                if screen == .aheadentry, let e = self.snapshot?.feed.first(where: { $0.workId == "tv:2:s2" }) { self.front = .entry(e) }
            }
        // on Up next and not out yet
        case .titleout:
            if let w = work("film:20") { front = .title(w) }
        case .titlesoon:
            var w = Work(id: "film:9001", kind: .film, title: "The Long Way Back", year: "2027")
            w.release = Stamp.today(Date().addingTimeInterval(40 * 86400))
            front = .title(w)
        case .titleseason: front = work("tv:1").map(Front.title)
        case .importer, .importing, .imported: front = .importer
        case .toplace:
            Task { @MainActor in
                // an order made, then its last three taken out, so they wait to be placed
                await self.seedRanks()
                guard let s = self.snapshot else { return }
                let placed = Library.ranked(s, kind: .film).placed
                await self.saveRankOrder(.film, Array(placed.dropLast(3)))
            }
        case .rerank:
            if let w = work("film:43"), let e = snap.myEntry(w.id) {
                front = .title(w)
                Task { @MainActor in
                    guard let me = self.me else { return }
                    try? await Task.sleep(for: .seconds(1))
                    // the films need an order first, as Ranked makes one the first time it opens
                    await self.seedRanks()
                    _ = try? await self.service.save(EntryDraft(workId: w.id, ratedOn: e.ratedOn, score: 9), userId: me.id, editId: e.id)
                    await self.rerated(w.id)
                }
            }
        case .you: front = .you
        case .settings, .settingsyou, .services, .credits, .closing, .crest, .yourai, .aikey, .openlogs: front = .you
        case .ailog:
            Task { @MainActor in
                await self.loadPicks()
                if let p = self.picks.first(where: { $0.action == .log }) { await self.takePick(p) }
            }
        case .character: front = .you; Task { @MainActor in try? await Task.sleep(for: .seconds(0.8)); self.picking = true }
        case .profile: front = .person("u-mo")
        case .title, .titlewatch: front = work("film:1").map(Front.title)
        case .titletv: front = work("tv:1").map(Front.title)
        case .titlenew: front = work("film:4").map(Front.title)
        case .addrun: titleOpen = .addRun; front = work("film:1").map(Front.title)
        case .tell: titleOpen = .tell; front = work("film:4").map(Front.title)
        case .sharelog: titleOpen = .share; front = work("film:7").map(Front.title)
        case .shareweek, .sharepage: front = .you
        case .byyear: front = .byYear
        case .byyearone, .byyearshare: front = .year(YearRef(kind: .film, year: 2023))
        case .creator: front = work("film:1").map(Front.title)
        case .joinlink: openLink(URL(string: "https://\(DeepLink.host)/i/HEIST7/Rooms/?by=rue")!)
        case .watching: front = work("tv:2").map(Front.title)
        case .log, .logday: if let w = work("film:4") { front = .title(w); later(LogTarget(work: w)) }
        case .logged: if let w = work("film:7") { front = .title(w); later(LogTarget(work: w, edit: snap.myEntry(w.id))) }
        case .entry: front = entry("e9").map(Front.entry)
        case .list: front = .list("tl1")
        case .listmine, .runedit: front = .list("tl3")
        case .curated: front = .list("rooms:scary")
        case .rankask: Task { @MainActor in try? await Task.sleep(for: .seconds(1.5)); await self.sharpen(.film) }
        // the second question of a run stays up (it used to close the sheet)
        // a log waiting for signal (the demo's outbox isn't kept)
        case .waiting: if let w = work("film:4") { outbox.add(PendingLog(draft: EntryDraft(workId: w.id, ratedOn: Stamp.today(), score: 8), work: w, parents: [])) }
        // Slow Horses had an episode yesterday: on Up next it wears "New episode"
        case .library: if let w = work("tv:3") { Task { await self.setUpNext(w, on: true, quiet: true) } }
        // a book in the lead, which has no wide still
        case .homebook:
            Task { @MainActor in
                guard let me = self.me else { return }
                try? await self.service.stopNow("tv:2", userId: me.id)
                try? await self.service.startNow("book:4", at: "p. 120 of 502", userId: me.id, started: true)
                await self.load()
            }
        // a show that fell off in season 3, for the year in review and the room's awards
        case .awards, .awardsall: Task { @MainActor in await self.seedSeasons() }
        case .milestone:
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let w = self.work("film:4") { self.milestone = Milestone(n: 100, work: w, score: 8) }
            }
        case .yearstory, .yearshark, .yearsymbols, .yearposter:
            Task { @MainActor in
                await self.seedSeasons()
                self.yearStoryAt = screen == .yearshark ? .shark : screen == .yearsymbols ? .symbols : screen == .yearposter ? .outro : nil
                self.yearStory = Review.storyYear(today: Stamp.today()) ?? String(Stamp.today().prefix(4))
            }
        // rating Slow Horses' third season well below the first: the shark comes picked
        case .sharknudge:
            Task { @MainActor in
                await self.seedSeasons()
                guard let s3 = self.snapshot?.work("tv:3:s3"), let show = self.snapshot?.work("tv:3") else { return }
                self.front = .title(show)
                try? await Task.sleep(for: .seconds(1))
                self.logging = LogTarget(work: s3, parents: [show])
            }
        // Me too on someone's post: their stars and bubbles filled in, not logged yet
        case .metoo:
            if let e = snap.feed.first(where: { $0.userId != snap.me.id && $0.work != nil && !PartID.isPart($0.workId)
                                                && snap.myEntry($0.workId) == nil && !($0.loved ?? []).isEmpty }),
               let w = e.work {
                front = .title(w); later(LogTarget(work: w, copy: e))
            }
        case .rankask2:
            Task { @MainActor in try? await Task.sleep(for: .seconds(1.5)); await self.sharpen(.film) }
            Task { @MainActor in try? await Task.sleep(for: .seconds(3.5)); self.ranking?.answer(.first) }
        default: break
        }
    }

    var me: Profile? { snapshot?.me }

    /// the demo's Slow Horses, logged a season at a time, falling off in season 3
    func seedSeasons() async {
        guard service.isDemo, let show = work("tv:3") else { return }
        let logs: [(String, Int, Int)] = [("me", 1, 9), ("me", 2, 8), ("me", 3, 4), ("u-mo", 1, 9), ("u-mo", 2, 9), ("u-mo", 3, 4), ("u-rue", 1, 10), ("u-rue", 3, 5)]
        for (u, n, score) in logs {
            let season = Work(id: "tv:3:s\(n)", kind: .tv, title: "Season \(n)")
            _ = try? await service.ensureWork(season, parents: [show])
            _ = try? await service.save(EntryDraft(workId: season.id, ratedOn: Stamp.today(), score: score), userId: u, editId: nil)
        }
        await load()
    }

    func seedAhead() async {
        guard service.isDemo, let show = work("tv:2") else { return }
        let season = Work(id: "tv:2:s2", kind: .tv, title: "Season 2")
        _ = try? await service.ensureWork(season, parents: [show])
        _ = try? await service.save(EntryDraft(workId: season.id, ratedOn: Stamp.today(), score: 10, note: "The best season of anything. That finale."), userId: "u-mo", editId: nil)
        await load()
    }

    func start() async {
        if launch.screen == .signin { phase = .signedOut; return }
        if launch.screen == .claim { phase = .claim(userId: "demo"); return }
        guard let id = await service.restore() else { phase = .signedOut; return }
        await enter(userId: id)
    }

    /// after any way of signing in: load you, or ask for a handle
    func enter(userId: String) async {
        loadError = nil
        visit += 1; loadedAt = nil; snapshot = nil
        do {
            let me: Profile
            do {
                guard let p = try await service.profile(id: userId) else { phase = .claim(userId: userId); return }
                me = p
                Self.keepProfile(p)
            } catch {
                // no signal, or the server fell over: open on the you we kept, not the sign-in
                // screen; it all loads when the line comes back, or the next time you open it
                guard let kept = Self.keptProfile(userId) else { throw error }
                snapshot = Self.nothingRead(kept)
                loadError = outbox.isOffline(error) ? "No connection. Logs you make now send when you're back." : "Couldn't load everything. Pull down to try again."
                phase = .ready
                return
            }
            await load(me)
            phase = .ready
            openLaunchScreen()
            await loadPicks()
            await followHeld()
            await refreshPush()
            await cameForward()
        } catch {
            loadError = RoomsError.plain(error)
            phase = .signedOut
        }
    }

    /// just you, with nothing read yet. Your orders in Ranked aren't known to be empty, so nothing
    /// may start new ones over them
    static func nothingRead(_ me: Profile) -> Snapshot {
        var s = Snapshot(me: me); s.ranksLoaded = false
        return s
    }

    /// you, kept on the phone so a start with no signal still opens the app
    static func keepProfile(_ p: Profile) {
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "keptProfile") }
    }
    static func keptProfile(_ id: String) -> Profile? {
        guard let d = UserDefaults.standard.data(forKey: "keptProfile"),
              let p = try? JSONDecoder().decode(Profile.self, from: d), p.id.lowercased() == id.lowercased() else { return nil }
        return p
    }

    func load(_ me: Profile? = nil) async {
        guard let me = me ?? self.me else { return }
        loads += 1
        let turn = loads, whose = visit, began = Date()
        do {
            var new = try await service.snapshot(for: me, keeping: snapshot)
            // runs from further afield than the snapshot goes, kept while the app's open
            let away = outsideRuns.filter { id in !new.themeLists.contains { $0.id == id } }
            if !away.isEmpty, let more = try? await service.runs(ids: away) { new.add(more) }
            guard whose == visit, turn > newest else { return }
            newest = turn
            keepOlder(under: snapshot, new: new)
            snapshot = new
            loadedAt = began
            loadError = nil
            // what's here now is newer than what was kept hold of; changes still to send go on top
            for id in new.feed.map(\.id) + new.mine.map(\.id) { opened[id] = nil }
            for p in outbox.waiting(for: me.id) where p.isChange == true { if let id = p.sentAs { editEntry(id) { $0 = p.draft.on($0) } } }
            if tab == .feed, phase == .ready, !service.isDemo { feedSeen() }
            findCurated()
            syncNative()
            // the line's good: anything still waiting goes
            if !service.isDemo, !sending, !outbox.waiting(for: me.id).isEmpty { Task { await sendWaiting() } }
        } catch {
            guard whose == visit else { return }
            if snapshot == nil { snapshot = Self.nothingRead(me) }
            loadError = RoomsError.plain(error)
        }
    }

    /// the line came back: send what waited, and if the app opened with no signal, load it all
    func backOnline() async {
        await sendWaiting()
        guard loadError != nil, let me else { return }
        await load(me)
        // what a start with no signal had to leave
        guard loadError == nil, phase == .ready else { return }
        await followHeld()
        await refreshPush()
        await cameForward()
    }

    /// load again if the last one's older than this; true if it did
    @discardableResult
    func freshen(_ seconds: TimeInterval = 60) async -> Bool {
        if let at = loadedAt, Date().timeIntervalSince(at) < seconds { return false }
        await load()
        return true
    }

    func claimed(_ me: Profile) async {
        Self.keepProfile(me)
        await load(me)
        phase = .ready
        // the invite that brought you here, tapped before you had an account
        await followHeld()
    }

    func signOut() async {
        await service.signOut()
        UserDefaults.standard.removeObject(forKey: "keptProfile")
        forgetOnPhone()
        visit += 1; loadedAt = nil
        snapshot = nil; loadError = nil; opened = [:]; quietUndo = nil; logging = nil; toast = nil
        picks = []; pickWorks = [:]
        // what the phone remembered about this person, so the next one starts fresh. The bell and
        // the Feed count from now, as they do for anyone arriving
        for k in ["feedRoom", "startDone", "recentSearches", "hearAnswered", "inviteClosed", "nowHidden", "staleSnooze", "shownAhead", "monthReviewed"] {
            UserDefaults.standard.removeObject(forKey: k)
        }
        nowHidden = [:]; snoozed = [:]; shownAhead = []
        notesSeen(); feedSeen()
        older = [:]; feedEnds = []; monthLogs = [:]; everyone = []; everyoneIs = .idle; outsideRuns = []
        front = nil
        tab = .home
        phase = .signedOut
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var opening = true
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("shelf") private var shelf = LibraryTab.Shelf.upNext

    var body: some View {
        let _ = K.fit(textSize)
        // CI's other shots go straight in; its splash shot holds the opening at its end
        let splash = opening && (model.launch.screen == nil || model.launch.screen == .splash)
        let ranked = model.phase == .ready && model.tab == .library && shelf == .ranked && !model.paperRanked
            && model.front == nil && model.invite == nil && model.ranking == nil && model.milestone == nil
        ZStack {
            K.ground.ignoresSafeArea()
            switch model.phase {
            case .starting:
                HeadsLoading()
            case .signedOut:
                SignInView()
                    .transition(.opacity)
            case .claim(let id):
                ClaimView(userId: id)
                    .transition(.opacity)
            case .ready:
                if model.launch.screen == .styles { StylesView() } else if model.launch.screen == .widgets { WidgetGallery().night() } else if model.launch.screen == .loading { LoadingGallery() } else { Shell() }
            }
        }
        .page()
        // a new Text Size draws everything again
        .id(textSize)
        .animation(.easeInOut(duration: 0.25), value: model.phase)
        .overlay {
            if splash { SplashView(hold: model.launch.screen == .splash) { opening = false }.night() }
        }
        // the clock and the keyboard go with what's on screen
        .preferredColorScheme(Flags.paper && !splash && !ranked ? .light : .dark)
    }
}
