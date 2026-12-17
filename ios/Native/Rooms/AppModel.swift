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

    init(launch: Launch) {
        self.launch = launch
        if launch.demo, let url = Bundle.main.url(forResource: "demo", withExtension: "json"),
           let data = try? Data(contentsOf: url), let demo = try? DemoService(json: data) {
            service = demo
        } else {
            service = SupabaseService()
        }
        switch launch.screen {
        case .feed: tab = .feed
        case .lists: tab = .lists
        case .library: tab = .library
        case .you: showingYou = true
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
