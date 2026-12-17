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
    var phase: Phase = .starting
    var snapshot: Snapshot?
    var tab: Tab = .home
    var showingYou = false
    var loadError: String?
    /// the sheet that search and title pages live in
    var front: Front?
    /// the log sheet, over the front sheet
    var logging: LogTarget?
    var toast: Toast?
    /// a poster on its way to Library once the sheets are down
    var flight: Work?

    init(launch: Launch) {
        self.launch = launch
        if launch.demo, let url = Bundle.main.url(forResource: "demo", withExtension: "json"),
           let data = try? Data(contentsOf: url), let demo = try? DemoService(json: data) {
            service = demo
        } else {
            service = SupabaseService()
        }
        switch launch.screen {
        case .feed, .feedroom:
            tab = .feed
            // the demo's room is The Pit (r1); the plain feed shot is Friends
            UserDefaults.standard.set(launch.screen == .feedroom ? "r1" : "", forKey: "feedRoom")
        case .lists: tab = .lists
        case .library: tab = .library
        case .you: showingYou = true
        default: break
        }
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
        case .search: front = .search
        case .title: front = work("film:1").map(Front.title)
        case .titletv: front = work("tv:1").map(Front.title)
        case .titlenew: front = work("film:4").map(Front.title)
        case .watching: front = work("tv:2").map(Front.title)
        case .log: if let w = work("film:4") { front = .title(w); later(LogTarget(work: w)) }
        case .logged: if let w = work("film:7") { front = .title(w); later(LogTarget(work: w, edit: snap.myEntry(w.id))) }
        case .entry: front = entry("e9").map(Front.entry)
        default: break
        }
    }

    var me: Profile? { snapshot?.me }

    func start() async {
        if launch.screen == .signin { phase = .signedOut; return }
        if launch.screen == .claim { phase = .claim(userId: "demo"); return }
        guard let id = await service.restore() else { phase = .signedOut; return }
        await enter(userId: id)
    }

    /// after any way of signing in: load you, or ask for a handle
    func enter(userId: String) async {
        do {
            guard let me = try await service.profile(id: userId) else { phase = .claim(userId: userId); return }
            await load(me)
            phase = .ready
            openLaunchScreen()
        } catch {
            loadError = RoomsError.plain(error)
            phase = .signedOut
        }
    }

    func load(_ me: Profile? = nil) async {
        guard let me = me ?? self.me else { return }
        do {
            snapshot = try await service.snapshot(for: me)
            loadError = nil
        } catch {
            if snapshot == nil { snapshot = Snapshot(me: me) }
            loadError = RoomsError.plain(error)
        }
    }

    func claimed(_ me: Profile) async {
        await load(me)
        phase = .ready
    }

    func signOut() async {
        await service.signOut()
        snapshot = nil
        showingYou = false
        tab = .home
        phase = .signedOut
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            K.ground.ignoresSafeArea()
            switch model.phase {
            case .starting:
                ProgressView().tint(K.secondary)
            case .signedOut:
                SignInView()
                    .transition(.opacity)
            case .claim(let id):
                ClaimView(userId: id)
                    .transition(.opacity)
            case .ready:
                if model.launch.screen == .styles { StylesView() } else { Shell() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.phase)
    }
}
