import SwiftUI
import RoomsKit

/// Four tabs (Home · Feed · Lists · Library), with + (log something) and your character top
/// right on every one. The tabs here are the foundation's first pass: the real screens come
/// in phases 2 to 5 (NATIVE.md).
struct Shell: View {
    @Environment(AppModel.self) private var model

    init() {
        let a = UITabBarAppearance()
        a.configureWithOpaqueBackground()
        a.backgroundColor = .black
        a.shadowColor = UIColor(white: 1, alpha: 0.12)
        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor(red: 0.39, green: 0.39, blue: 0.40, alpha: 1)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor(red: 0.39, green: 0.39, blue: 0.40, alpha: 1)]
        // the tab you're on is in the app's orange, as the web app's nav is
        let orange = UIColor(red: 0xFC / 255, green: 0x4B / 255, blue: 0x01 / 255, alpha: 1)
        item.selected.iconColor = orange
        item.selected.titleTextAttributes = [.foregroundColor: orange]
        a.stackedLayoutAppearance = item
        a.inlineLayoutAppearance = item
        a.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            ForEach(Tab.allCases) { tab in
                TabScreen(tab: tab)
                    .tabItem { Label(tab.label, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .tint(K.orange)
        .onChange(of: model.tab) { _, _ in Haptics.tap() }
        .sheet(item: $model.front) { f in
            FrontSheet(start: f)
        }
        .sheet(item: $model.ranking) { a in
            RankAskSheet(ask: a).presentationDetents([.height(480)]).presentationDragIndicator(.visible).presentationBackground(K.ground)
        }
        .overlay { if model.front == nil { ToastView(bottom: 70) } }
        .overlay { FlightView() }
    }
}

/// one tab: its big title with + and you on the right, then its content
struct TabScreen: View {
    @Environment(AppModel.self) private var model
    var tab: Tab

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TabHeader(title: tab == .home ? "" : tab.label)
                if let snap = model.snapshot {
                    switch tab {
                    case .home: HomeTab(snap: snap)
                    case .feed: FeedTab(snap: snap)
                    case .lists: ListsTab(snap: snap)
                    case .library: LibraryTab(snap: snap)
                    }
                }
                if let e = model.loadError {
                    Text(e).font(K.sub).foregroundStyle(K.secondary).padding(K.gutter)
                }
            }
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.load() }
        .background(K.ground)
        .task {
            // CI's shots of For you and of what's under Up next scroll down to them
            let to: String? = tab == .home && model.launch.screen == .foryou ? "foryou"
                : tab == .library && model.launch.screen == .upnextmore ? "upnextmore" : nil
            guard let to else { return }
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { reader.scrollTo(to, anchor: .top) }
        }
        }
    }
}

struct TabHeader: View {
    @Environment(AppModel.self) private var model
    var title: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if !title.isEmpty { Text(title).font(K.display).foregroundStyle(K.text) }
            Spacer()
            Button {
                model.open(.search)
            } label: {
                Image(systemName: "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 34, height: 34).background(Circle().fill(.white))
            }
            .accessibilityLabel("Log something")
            BellButton()
            Button { model.open(.you) } label: { CharacterView(model.me, size: 38) }
                .accessibilityLabel("You")
        }
        .padding(.horizontal, K.gutter)
        .padding(.top, 8)
        .padding(.bottom, 18)
    }
}

/// "What happened", with how many are new since you last looked (the bell in index.html)
struct BellButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var jolt = false

    var body: some View {
        let n = model.freshNotes
        Button { model.open(.notes) } label: {
            Image(systemName: "bell").font(.system(size: 16, weight: .semibold)).foregroundStyle(K.text)
                .frame(width: 34, height: 34).background(Circle().fill(K.raised))
                .rotationEffect(.degrees(jolt ? 14 : 0), anchor: .top)
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(n > 9 ? "9+" : "\(n)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(K.orange))
                            .offset(x: 5, y: -4)
                    }
                }
        }
        .accessibilityLabel(n > 0 ? "What happened, \(n) new" : "What happened")
        .onChange(of: n) { old, new in
            // it shakes when something arrives, not every time the page redraws
            guard new > old, !calm else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.2)) { jolt = true }
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(240)); withAnimation(.spring) { jolt = false } }
        }
    }
}
