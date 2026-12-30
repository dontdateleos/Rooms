import SwiftUI
import CoreSpotlight
import RoomsKit

@main
struct RoomsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel(launch: .current)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(K.orange)
                .modifier(CalmMotion())
                .task {
                    // a tapped notification opens what it was about, as a link would
                    AppDelegate.opened = { u in model.openLink(u) }
                    await model.start()
                }
                // an invite, someone's page or a title, from a link or printrun://
                .onOpenURL { model.openLink($0) }
                .onChange(of: scenePhase) { _, now in if now == .active { Task { await model.cameForward() } } }
                // one of your titles, found in the iPhone's own search
                .onContinueUserActivity(CSSearchableItemActionType) { a in
                    if let id = a.userInfo?[CSSearchableItemActivityIdentifier] as? String, let u = URL(string: "\(DeepLink.scheme)://work/\(id)") { model.openLink(u) }
                }
                .onReceive(NotificationCenter.default.publisher(for: SpokenLog.came)) { _ in Task { await model.takeSpoken() } }
                .onReceive(NotificationCenter.default.publisher(for: QuickAction.came)) { _ in Task { await model.takeQuick() } }
                // a step taken on the widget or the lock screen while the app is running goes now
                .onReceive(NotificationCenter.default.publisher(for: Step.came)) { _ in Task { await model.cameForward() } }
        }
    }
}

/// Reduce Motion: every bounce, spring and stagger becomes a short plain fade (NATIVE.md,
/// "everything respects Reduce Motion"); the views that move things across the screen check
/// it themselves too.
struct CalmMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content) -> some View {
        content.transaction { t in if calm, t.animation != nil { t.animation = .easeInOut(duration: 0.15) } }
    }
}

/// How the app was launched. `-demo` runs on the seeded demo with no network for data;
/// `-screen <name>` opens straight onto one screen, which is how CI photographs each of them.
struct Launch {
    var demo: Bool
    var screen: Screen?

    enum Screen: String, CaseIterable {
        case signin, claim, home, feed, lists, library, you, styles
        // phase 2: logging
        case search, searchideas, title, titletv, titlenew, watching, log, logged
        // phase 3: the Feed
        case feedroom, entry
        // phase 4: Home and Lists
        case homenow, foryou, list, listmine, runedit, curated, newlist
        // phase 5: Library and You
        case journal, journallist, ranked, rankask, rankask2, homebook, waiting, settings, character, profile
        // phase 6: rooms and finding people
        case room, newroom, findpeople, widgets, awards, awardsall, yearstory, yearshark, yearsymbols, yearposter
        // the bubbles, used more: a shark nudged, Me too from the Feed
        case sharknudge, metoo
        // a Letterboxd file read, and brought in
        case importer, importing, imported, invite, feedalone
        // Miami Vice re-rated from 2 stars to 4½: asked where it goes now
        case rerank
        // the Feed: Everyone, and Home scrolled to Popular this week
        case everyone, popular
        // Home: Tonight and Out this week; Your month's sheet; Coming out
        case tonight, month, soon
        // Tonight's reel, waiting and stopped; the year card; a room's offer of notifications;
        // search for someone new
        case spin, spinlanded, yearcard, hear, seenany
        // Ranked with three films not placed yet, leading
        case toplace
        // a title page's sheets: add to a run, tell someone
        case addrun, tell
        // share as a picture: a log, your week, a room's year
        // your best of each year, one year of it, and that year as a picture
        case byyear, byyearone, byyearshare
        case sharelog, shareweek, shareyear
        // the room page's symbol picker
        case roomsymbol
        // whoever opened the room, looking at who's in it
        case roompeople
        // your 100th log, its number cut out
        case milestone
        // your page as a picture, on the paper
        case sharepage
        // the waits: a page, a pull, a search
        case loading
        // a new arrival's Home: bring your people in, then log three
        case start
        // a director's page, from Heat
        case creator
        // an invite link tapped in a chat
        case joinlink
        // phase 6: the parity pass
        case bell, upnextmore
        // something not out yet; a show's page down at its episodes
        case titlesoon, titleseason
        // a title page at Where to watch; Settings' own pages, and its foot
        case titlewatch, settingsyou, services, credits, closing, crest
        // the log sheet with its calendar open
        case logday
        // words about a season you haven't reached, in the Feed and on their own page
        case ahead, aheadentry
        // what the room wants to watch, shared and not yet; something on Up next not out yet
        case roomwants, roomwantsask, titleout
        // Ranked with a row held, on its way up; the Journal's search and filters open
        case rankdrag, journalfind
        // the opening, held at its end
        case splash
        // your AI: its page, a key just made, a log it sent (its pick on Home is in home)
        case yourai, aikey, ailog, openlogs
    }

    static var current: Launch {
        let args = ProcessInfo.processInfo.arguments
        let screen = args.firstIndex(of: "-screen").flatMap { i in i + 1 < args.count ? Screen(rawValue: args[i + 1]) : nil }
        return Launch(demo: args.contains("-demo"), screen: screen)
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case home, feed, lists, library
    var id: String { rawValue }
    var label: String {
        switch self { case .home: "Home"; case .feed: "Feed"; case .lists: "Runs"; case .library: "Library" }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .feed: "text.alignleft"
        case .lists: "square.stack"
        case .library: "books.vertical"
        }
    }
}
