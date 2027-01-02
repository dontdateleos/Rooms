import SwiftUI
import RoomsKit

/// Four tabs (Home · Feed · Lists · Library) in our own bar, with the orange + (log something)
/// in the middle of it so logging is under your thumb on every tab. Bell and your character
/// stay top right.
struct Shell: View {
    @Environment(AppModel.self) private var model
    @Namespace private var zoom
    @AppStorage("shelf") private var shelf = LibraryTab.Shelf.upNext

    init() {
        let a = UITabBarAppearance()
        a.configureWithOpaqueBackground()
        a.backgroundColor = .black
        // what's picked in a segmented control is orange too; in the dark it's the phone's grey
        if Flags.paper { UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(K.two(0xFF5A1F, 0x636366)) }
        a.shadowColor = UIColor(white: 1, alpha: 0.12)
        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor(red: 0.39, green: 0.39, blue: 0.40, alpha: 1)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor(red: 0.39, green: 0.39, blue: 0.40, alpha: 1)]
        // the tab you're on is in the app's orange, as the web app's nav is
        let orange = UIColor(K.orange)
        item.selected.iconColor = orange
        item.selected.titleTextAttributes = [.foregroundColor: orange]
        a.stackedLayoutAppearance = item
        a.inlineLayoutAppearance = item
        a.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
        // pulling down shows your character instead of the spinner (PullFace)
        UIRefreshControl.appearance().tintColor = .clear
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            ForEach(Tab.allCases) { tab in
                TabScreen(tab: tab)
                    .toolbar(.hidden, for: .tabBar)
                    .tag(tab)
            }
        }
        .tint(K.orange)
        .environment(\.zoomSpace, zoom)
        .overlay(alignment: .bottom) { TabBar().page(!(model.tab == .library && shelf == .ranked && !model.paperRanked)) }
        .onChange(of: model.tab) { _, _ in Haptics.tap() }
        .sheet(item: $model.front) { f in
            FrontSheet(start: f)
                .modifier(ZoomIn(id: f.zoomID, ns: zoom))
        }
        .modifier(RankHost(here: model.front == nil))
        .sheet(item: $model.invite) { InviteSheet(offer: $0) }
        .modifier(YearStoryHost(here: model.front == nil))
        .modifier(MilestoneHost(here: model.front == nil))
        // with the title up there, the note has a line of its own (TabHeader)
        .overlay(alignment: .topLeading) { if !Flags.quietFan { WaitingNote().padding(.leading, K.gutter).padding(.top, 16) } }
        .overlay { if model.front == nil { ToastView(bottom: 96) } }
        .overlay { FlightView() }
    }
}

struct JumpKey: EnvironmentKey { static let defaultValue: (String) -> Void = { _ in } }
extension EnvironmentValues { var jump: (String) -> Void { get { self[JumpKey.self] } set { self[JumpKey.self] = newValue } } }

/// one tab: its big title with + and you on the right, then its content
struct TabScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var tab: Tab
    @AppStorage("shelf") private var shelf = LibraryTab.Shelf.upNext
    @State private var riseT = 1.0
    @State private var pull = Pull()
    /// scrolled past the fan, so it stops moving where nobody can see it
    @State private var past = false
    /// off the top at all: the clock gets its black strip then, and not before
    @State private var moved = !Flags.quietFan || Flags.titleOnFan

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TabHeader(title: tab == .home ? "" : tab.label, opened: FanBanner.launched, showing: model.tab == tab && !past)
                    .zIndex(1)  // over the light, which comes up from the content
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
            .modifier(Play(t: riseT, frames: Moves.rise12))
            .background {
                GeometryReader { g in Color.clear.preference(key: PullKey.self, value: g.frame(in: .named("pull")).minY) }
            }
        }
        // a screen inside can send the page to one of its parts (the Journal's bars)
        .environment(\.jump, { id in withAnimation(.easeInOut(duration: 0.35)) { reader.scrollTo(id, anchor: .top) } })
        .coordinateSpace(.named("pull"))
        .modifier(ScrollTrack(pull: pull) { y in
            let gone = y > FanBanner.depth + 80
            if gone != past { past = gone }
            let away = !Flags.quietFan || Flags.titleOnFan || y > 6
            if away != moved { withAnimation(.easeOut(duration: 0.15)) { moved = away } }
            let by = max(0, -y)
            if abs(by - pull.by) > 0.5 || (by == 0 && pull.by != 0) { pull.by = by }
        })
        .overlay(alignment: .top) { if !calm { PullFace(pull: pull) } }
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, TabBar.height + 12, for: .scrollContent)
        .refreshable {
            pull.busy = true
            await model.load()
            if tab == .feed, model.everyoneIs != .idle { await model.loadEveryone() }
            pull.busy = false
        }
        .background(K.ground)
        .overlay(alignment: .top) { TopFade().opacity(moved ? 1 : 0) }
        // Ranked stays as it was
        .page(!(tab == .library && shelf == .ranked && !model.paperRanked))
        .onChange(of: model.tab) { was, now in
            guard now == tab, was != tab, !calm else { return }
            withAnimation(.linear(duration: 0.34)) { riseT += 1 }
        }
        .task {
            // CI's shots of For you and of what's under Up next scroll down to them
            let to: String? = tab == .home && model.launch.screen == .foryou ? "foryou"
                : tab == .home && model.launch.screen == .popular ? "popular"
                : tab == .home && model.launch.screen == .tonight ? "tonight"
                : tab == .home && model.launch.screen == .soon ? "soon"
                : tab == .library && model.launch.screen == .upnextmore ? "upnextmore" : nil
            guard let to else { return }
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { reader.scrollTo(to, anchor: .top) }
        }
        }
    }
}

/// How far a tab is scrolled from the top, less than nothing while it's pulled down. The scroll
/// view says so itself from iOS 18; reading the content's place through a preference stops
/// hearing about scrolling on newer versions, so that's only for iOS 17.
struct ScrollTrack: ViewModifier {
    var pull: Pull
    var moved: (CGFloat) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in moved(y) }
        } else {
            content.onPreferenceChange(PullKey.self) { v in
                if pull.rest == nil { pull.rest = v }
                moved((pull.rest ?? v) - v)
            }
        }
    }
}

struct TabHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.paper) private var paper
    var title: String

    /// when this tab was last arrived on: the fan opens from then
    var opened: Date = .distantPast
    var showing = true

    var body: some View {
        if Flags.titleOnFan { printed } else if Flags.quietFan { quiet } else { band }
    }

    /// the title printed on the fan itself: black on its widest white stripe, low on the left where
    /// that stripe is deepest. The fan's point is on the right for that, and its last black wedge
    /// runs into the page, so the band has no hard bottom edge
    private var printed: some View {
        let tall = FanBanner.depth >= 96  // short phones keep it all on one line
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if tall {
                    HStack(spacing: 10) {
                        Spacer(minLength: 0)
                        if title == Tab.lists.label { newRun }
                        buttons
                    }
                    Spacer(minLength: 0)
                    words
                } else {
                    HStack(spacing: 10) {
                        words
                        Spacer(minLength: 0)
                        if title == Tab.lists.label { newRun }
                        buttons.fixedSize()
                    }
                }
            }
            .padding(.horizontal, K.gutter).padding(.top, 11).padding(.bottom, TitleFan.foot)
            .frame(maxWidth: .infinity, minHeight: tall ? FanBanner.depth + 16 : 78, alignment: .leading)
            .backgroundPreferenceValue(FanWords.self) { words in
                GeometryReader { g in TitleFan(words: words.map { g[$0] }, opened: opened, running: showing) }
            }
            WaitingNote().padding(.horizontal, K.gutter).padding(.top, 12)
        }
        .padding(.bottom, title.isEmpty ? 8 : 16)
    }

    @ViewBuilder private var words: some View {
        if title.isEmpty {
            if let s = model.snapshot { HomeLine(snap: s, ink: true) }
        } else {
            Text(title).font(paper ? .fit(size: 38, weight: .bold) : .plain(size: 34, weight: .bold)).tight(38).foregroundStyle(TitleFan.ink).lineLimit(1).minimumScaleFactor(0.6).onFan()
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// title, bell and head on one line, the fan in charcoal behind them and up under the clock
    private var quiet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if title.isEmpty {
                    if let s = model.snapshot { HomeLine(snap: s) }
                } else {
                    Text(title).font(K.display).foregroundStyle(K.text).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                if title == Tab.lists.label { newRun }
                buttons.fixedSize()
            }
            .frame(minHeight: 46)
            WaitingNote()
        }
        .padding(.horizontal, K.gutter).padding(.top, 10).padding(.bottom, 14)
        .background {
            // drawn well past the top, so the wedges run up under the clock and a pull down
            // doesn't show where they stop
            if !Flags.coverLight {
                FanBanner(opened: opened, running: showing, quiet: true)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.2), .init(color: .clear, location: 0.95)], startPoint: .leading, endPoint: .trailing))
                    .padding(.top, -240)
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private var newRun: some View {
        let make = { Haptics.tap(); model.makingRun = true }
        if Flags.titleOnFan {
            // dark like the bell beside it: a white one goes missing on the white stripes
            Button(action: make) {
                Text("+ New run").font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text)
                    .padding(.horizontal, 14).frame(height: 38).background(Capsule().fill(K.plate))
            }
            .fixedSize()
        } else {
            Button("+ New run", action: make).buttonStyle(UpNextChipStyle(on: false)).fixedSize()
        }
    }

    private var band: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the fan's a band across the top of every tab, right under the clock, with the bell
            // and your head sitting on it (the owner's pick, C)
            FanBanner(opened: opened, running: showing)
                .frame(height: FanBanner.depth)
                .overlay(alignment: .topTrailing) { buttons.padding(.top, 11).padding(.trailing, K.gutter) }
            if !title.isEmpty {
                HStack(alignment: .center) {
                    Text(title).font(K.display).foregroundStyle(K.text)
                    Spacer()
                    if title == Tab.lists.label { newRun }
                }
                .padding(.horizontal, K.gutter).padding(.top, 12)
            }
        }
        .padding(.bottom, 18)
    }

    private var buttons: some View {
        HStack(alignment: .center, spacing: 10) {
            if title == Tab.feed.label {
                // finding your people lives where your people are
                Button {
                    model.peopleSearch = true
                    model.open(.search)
                } label: {
                    Image(systemName: "person.badge.plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text)
                        .frame(width: 38, height: 38).background(Circle().fill(K.plate))
                }
                .accessibilityLabel("Find people")
            }
            BellButton()
            Button { model.open(.you) } label: {
                CharacterView(model.me, size: 24, whole: true).frame(width: 38, height: 38).background(Circle().fill(K.plate))
            }
            .accessibilityLabel("You")
        }
    }
}

/// Print Run's pattern from the Thinkswim website: five black wedges fanning out from the
/// bottom-left corner over the site's grey. It opens when you arrive on a tab, then drifts,
/// the way the site's fan does (fanner in site.js). Still for Reduce Motion.
struct FanBanner: View {
    /// the fan opens once, when the app starts; switching tabs doesn't open it again
    static let launched = Date()
    /// deep enough to show the point the wedges open from (the owner's pick, B: 120 on a 390pt
    /// phone). Phones shorter than 844 give the difference back, never under 60, so Tonight's
    /// buttons stay above the tab bar on Home's first screen.
    @MainActor static var depth: CGFloat {
        let s = UIScreen.main.bounds.size
        return max(60, (s.width * 7 / 23).rounded() - max(0, 844 - s.height))
    }
    @Environment(\.accessibilityReduceMotion) private var calm
    var opened: Date
    var running = true
    /// charcoal on black, behind a title, rather than black on the site's grey
    var quiet = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: calm || !running)) { tl in
            let t = tl.date.timeIntervalSince(opened)
            let open = calm ? 1 : 0.04 + 0.96 * Self.ease((t - 0.15) / 1.2)
            let drift = calm ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(quiet ? K.ground : Color(hex: 0xE8E9EB)))
                ctx.fill(Self.wedges(size, open: open, t: drift), with: .color(Color(hex: quiet ? 0x232326 : 0x0D0D0D)))
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    static func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }

    /// the site's maths: a quarter turn, the wedges bunched towards the start, each 0.62 of its step;
    /// the drift breathes the spread and turns it a touch
    static func wedges(_ size: CGSize, open: Double, t: Double) -> Path {
        // drawn in the mockup's 23:7 box and scaled to cover, as the site's SVG is
        // (preserveAspectRatio slice), so a wide banner doesn't squeeze the wedges into the corner
        let w = size.width, h = max(size.height, size.width * 7 / 23), n = 9.0, r = 3 * max(w, h)
        let lift = (h - size.height) / 2
        let a0 = -Double.pi / 2 + 0.02 * sin(t * 0.22)
        let sp = Double.pi / 2 * open * (1 + 0.025 * sin(t * 0.6))
        func a(_ q: Double) -> Double { a0 + sp * pow(q / n, 1.15) }
        var p = Path()
        for m in 0..<5 {
            let k = Double(m * 2), t0 = a(k), t1 = t0 + (a(k + 1) - t0) * 0.62
            p.move(to: CGPoint(x: 0, y: h - lift))
            p.addLine(to: CGPoint(x: r * cos(t0), y: h - lift + r * sin(t0)))
            p.addLine(to: CGPoint(x: r * cos(t1), y: h - lift + r * sin(t1)))
            p.closeSubpath()
        }
        return p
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
                .frame(width: 38, height: 38).background(Circle().fill(K.plate))
                .rotationEffect(.degrees(jolt ? 14 : 0), anchor: .top)
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(n > 9 ? "9+" : "\(n)").font(.fit(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(K.two(0xFFFFFF, 0x0D0D0D))
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(K.two(0x111010, 0xFF5A1F)))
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

/// The bottom bar: Home · Feed · + · Lists · Library. The + is an action, not a page, so it
/// opens search and the tab you were on stays put.
struct TabBar: View {
    static let height: CGFloat = 64
    /// the space either side of the + and the selected tab's pill, so they never touch
    static let gap: CGFloat = 3
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var pops: [Tab: Double] = [:]
    @State private var again: Set<Tab> = []
    @State private var plusT = 0.0

    var body: some View {
        HStack(spacing: 0) {
            item(.home)
            item(.feed)
            // a tap searches; holding it offers what you're on (QuickLog.swift)
            Menu {
                PlusMenu()
            } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(K.onOrange)
                    // a slim pill in the app's orange, flat, no glow (the owner's call); the
                    // whole slot still takes the tap
                    .frame(width: 56, height: 38)
                    .background(Capsule().fill(K.orange))
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .contentShape(Rectangle())
            } primaryAction: {
                Haptics.tap()
                model.open(.search)
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Log something")
            item(.lists)
            item(.library)
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background { bar }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .onChange(of: model.landed) { _, _ in
            guard !calm else { return }
            pop(.library, again: false)
            withAnimation(.linear(duration: 1.3)) { plusT += 1 }
        }
    }

    private func pop(_ t: Tab, again a: Bool) {
        guard !calm else { return }
        if a { again.insert(t) } else { again.remove(t) }
        withAnimation(.linear(duration: a ? 0.45 : 0.32)) { pops[t, default: 1] += 1 }
    }

    private func item(_ t: Tab) -> some View {
        let on = model.tab == t
        return Button {
            pop(t, again: on)
            model.tab = t
        } label: {
            VStack(spacing: 3) {
                Image(systemName: t.symbol).font(.system(size: 19, weight: .medium)).symbolVariant(on ? .fill : .none)
                    .foregroundStyle(on ? K.orange : K.text)
                    .frame(height: 24)
                    .modifier(Play(t: pops[t] ?? 1, frames: again.contains(t) ? Moves.tabAgain : Moves.tabPop, anchor: UnitPoint(x: 0.5, y: 0.9)))
                    .overlay(alignment: .topTrailing) {
                        if t == .feed && model.tab != .feed && model.feedDot {
                            Circle().fill(K.orange).frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(K.two(0xF8F6F1, 0x2B2B2B), lineWidth: 2))
                                .offset(x: 6, y: -1)
                                .transition(.scale.combined(with: .opacity))
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .top) {
                        if t == .library {
                            Text("+1").font(.fit(size: 11, weight: .heavy)).foregroundStyle(K.onOrange)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(K.orange))
                                .modifier(Play(t: plusT, frames: Moves.tabPlus))
                                .offset(y: -14)
                                .allowsHitTesting(false)
                        }
                    }
                Text(t.label).font(.fit(size: 11, weight: .medium))
            }
            .foregroundStyle(on ? K.orangeText : K.text)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background { if on { Capsule().fill(K.two(0xE2DFD6, 0xFFFFFF, 1, 0.09)).padding(.horizontal, TabBar.gap) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t == .feed && !on && model.feedDot ? "Feed, new from your people" : t.label)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }

    @ViewBuilder private var bar: some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            Color.clear.glassEffect(.regular.tint(K.two(0xF8F6F1, 0x2C2C2E, 0.75, 0.6)), in: Capsule())
        } else {
            plain
        }
        #else
        plain
        #endif
    }

    private var plain: some View {
        Capsule().fill(.ultraThinMaterial)
            .overlay(Capsule().fill(K.two(0xF8F6F1, 0x2C2C2E, 0.8, 0.7)))
            .overlay(Capsule().stroke(K.two(0x111010, 0xFFFFFF, 0.13, 0.12)))
    }
}

/// "Which do you like more?" goes up over whatever's open: the tabs, or a title's sheet
/// (a sheet can't be put up from under another one)
struct RankHost: ViewModifier {
    @Environment(AppModel.self) private var model
    var here: Bool
    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { here && model.ranking != nil }, set: { if !$0 { model.dropRank() } })) {
            ZStack {
                if let a = model.ranking {
                    RankAskSheet(ask: a).id(a.id)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                removal: .move(edge: .leading).combined(with: .opacity)))
                }
            }
            .presentationDetents([.height(480)]).presentationDragIndicator(.visible).presentationBackground(K.sheet).page()
        }
    }
}

/// what scrolls up goes under a fade, not straight under the clock: solid behind the status
/// bar, gone by its bottom edge
struct TopFade: View {
    var body: some View {
        // only as tall as the clock's strip, so it never darkens the fan's top edge
        GeometryReader { g in
            let top = g.safeAreaInsets.top
            LinearGradient(stops: [.init(color: K.ground, location: 0), .init(color: K.ground, location: Flags.coverLight ? 0.5 : 0.8), .init(color: K.ground.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                // longer and softer over a lit page, where a hard edge would show
                .frame(height: top + (Flags.coverLight ? 24 : 0))
                .offset(y: -top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// the year in review, full screen, from whichever sheet is on top: a cover asked for from
/// under an open sheet never shows (You lives in one)
/// a milestone's sheet, from wherever is on top (as YearStoryHost)
struct MilestoneHost: ViewModifier {
    @Environment(AppModel.self) private var model
    var here: Bool
    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { here ? model.milestone : nil }, set: { if $0 == nil { model.milestone = nil } })) {
            MilestoneSheet(m: $0).page()
        }
    }
}

struct YearStoryHost: ViewModifier {
    @Environment(AppModel.self) private var model
    var here: Bool
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(get: { here && model.yearStory != nil }, set: { if !$0 { model.yearStory = nil } })) {
            if let y = model.yearStory { YearStoryView(year: y, startAt: model.yearStoryAt).night() }
        }
    }
}
