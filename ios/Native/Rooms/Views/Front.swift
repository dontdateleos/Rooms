import SwiftUI
import RoomsKit

/// The sheet search and title pages live in: one NavigationStack, so a title opens from
/// search, and a title from another title's "More like this", with a back button.
struct FrontSheet: View {
    @Environment(AppModel.self) private var model
    var start: Front
    @State private var path = NavigationPath()

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            Group {
                switch start {
                case .search: SearchView()
                case .title(let w): TitlePage(hit: w)
                case .entry(let e): EntryView(entry: e)
                case .list(let id): ListPage(listId: id)
                case .you: YouPage()
                case .person(let id): PersonPage(id: id)
                case .notes: NotesPage()
                case .importer: ImportView()
                case .spin: SpinView()
                case .byYear: ByYearPage()
                case .year(let y): YearPage(ref: y)
                }
            }
            .navigationDestination(for: Work.self) { TitlePage(hit: $0).environment(\.pushed, true) }
            .navigationDestination(for: ListRef.self) { ListPage(listId: $0.id).environment(\.pushed, true) }
            .navigationDestination(for: CreatorRef.self) { CreatorPage(ref: $0).environment(\.pushed, true) }
            .navigationDestination(for: YearRef.self) { YearPage(ref: $0).environment(\.pushed, true) }
            .navigationDestination(for: PersonRef.self) { PersonPage(id: $0.id).environment(\.pushed, true) }
            .navigationDestination(for: YouStop.self) { stop in
                Group { switch stop { 
                    case .settings: SettingsPage()
                    case .name: SettingsName()
                    case .services: SettingsServices()
                    case .importer: ImportView()
                    case .ai: YourAIPage()
                    case .blocked: SettingsBlocked()
                    case .credits: SettingsCredits()
                    case .closing: SettingsClose()
                }  }.environment(\.pushed, true)
            }
        }
        .modifier(RankHost(here: model.logging == nil))
        .modifier(YearStoryHost(here: model.logging == nil))
        .modifier(MilestoneHost(here: model.logging == nil))
        .tint(.white)
        // posters in here aren't what a page zooms out of
        .environment(\.zoomSpace, nil)
        .task {
            // CI's shot of settings goes there from You, and a director's page from Heat
            if start == .you, let sc = model.launch.screen, [Launch.Screen.settings, .settingsyou, .services, .credits, .closing, .crest, .yourai, .aikey, .openlogs].contains(sc) {
                try? await Task.sleep(for: .seconds(0.6))
                path.append(YouStop.settings)
                let stops: [Launch.Screen: YouStop] = [.settingsyou: .name, .services: .services, .credits: .credits, .closing: .closing, .yourai: .ai, .aikey: .ai]
                if let stop = stops[sc] {
                    try? await Task.sleep(for: .seconds(0.5))
                    path.append(stop)
                }
            }
            if case .title(let w) = start, model.launch.screen == .creator, let c = w.creator {
                try? await Task.sleep(for: .seconds(0.8))
                path.append(CreatorRef(name: c, kind: w.kind))
            }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).night()
        .overlay { ToastView(bottom: 24) }
        .sheet(item: $model.logging) { t in
            LogSheet(target: t)
        }
    }
}

/// A poster dropping into Library once the sheets are down: it's in your journal now.
struct FlightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var flying: Work?
    @State private var landed = false

    var body: some View {
        GeometryReader { g in
            if let w = flying {
                Poster(work: w, width: 120)
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                    .scaleEffect(landed ? 0.16 : 1)
                    .opacity(landed ? 0.2 : 1)
                    .rotationEffect(.degrees(landed ? 8 : 0))
                    .position(landed ? CGPoint(x: 22 + (g.size.width - 44) * 0.9, y: g.size.height - 70)
                                     : CGPoint(x: g.size.width / 2, y: g.size.height * 0.42))
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .onChange(of: model.front) { _, now in if now == nil { fly() } }
        .onChange(of: model.flight) { _, _ in if model.front == nil { fly() } }
    }

    private func fly() {
        guard let w = model.flight else { return }
        model.flight = nil
        if calm { return }
        landed = false
        flying = w
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            withAnimation(.easeIn(duration: 0.55)) { landed = true }
            try? await Task.sleep(for: .milliseconds(560))
            Haptics.tap()
            flying = nil
            model.landed += 1
        }
    }
}
