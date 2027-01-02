import SwiftUI
import UniformTypeIdentifiers
import RoomsKit

// Library: Up next (what you mean to get to), Journal (everything you've finished, by
// month) and Ranked (your own order, per kind). From renderShelf, paintDiary and
// cabinetRows in index.html; what each one reads is in RoomsKit's Library and Rank.

struct LibraryTab: View {
    var snap: Snapshot
    @AppStorage("shelf") private var shelf = Shelf.upNext

    /// what you're on, else what's first on Up next
    private var lead: Work? {
        Library.onNow(snap).lazy.compactMap { $0.work ?? snap.work($0.workId) }.first ?? Library.upNext(snap, today: Stamp.today()).first
    }

    enum Shelf: String, CaseIterable { case upNext = "Up next", journal = "Journal", ranked = "Ranked" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Group {
                if Flags.coverLight {
                    LineTabs(all: Shelf.allCases, on: $shelf) { $0.rawValue }
                } else {
                    Picker("", selection: $shelf.animation(.easeOut(duration: 0.2))) {
                        ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, K.gutter)
            .onChange(of: shelf) { _, _ in Haptics.tap() }

            switch shelf {
            case .upNext: UpNextShelf(snap: snap)
            case .journal: JournalShelf(snap: snap)
            case .ranked: RankedShelf(snap: snap)
            }
        }
        // Ranked keeps the look it had, charcoal fan and all
        .lit(by: shelf == .ranked ? nil : lead, tab: .library)
    }
}

/// a row of chips that scrolls sideways
struct ChipRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { content }.padding(.horizontal, K.gutter)
        }
        .scrollIndicators(.hidden)
        // the last chip fades out at the edge, so a cut-off one reads as "there's more"
        // rather than a word chopped in half
        .mask(HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 28)
        })
    }
}

/// the big grey card a shelf starts with
struct ShelfHero<Actions: View>: View {
    var title: String
    var sub: String? = nil
    @ViewBuilder var actions: Actions
    @Environment(\.paper) private var paper
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(paper ? .fit(size: 22, weight: .bold) : .plain(size: 22, weight: .bold)).foregroundStyle(K.text).fixedSize(horizontal: false, vertical: true)
            if let sub { Text(sub).font(K.sub).foregroundStyle(K.secondary) }
            HStack(spacing: 10) { actions }
        }
        .card(padding: 18)
        .padding(.horizontal, K.gutter)
    }
}

/// nothing here yet, and the one thing to do about it
struct ShelfEmpty: View {
    var title: String
    var text: String
    /// one cut-out symbol in place of the dozing face
    var symbol: String? = nil
    var action: String? = nil
    var go: () -> Void = {}
    var body: some View {
        VStack(spacing: 10) {
            if let symbol { Cut(name: symbol, size: 96).foregroundStyle(K.text).padding(.bottom, 14) }
            else { EmptyFace().padding(.bottom, 6) }
            Text(title).font(K.section).foregroundStyle(K.text)
            Text(text).font(K.body).foregroundStyle(K.secondary).multilineTextAlignment(.center)
            if let action { Button(action, action: go).buttonStyle(PillButtonStyle(wide: false)).padding(.top, 8) }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 36).padding(.vertical, 40)
    }
}

/// moves the one being dragged to where it's held, live
struct MoveDrop: DropDelegate {
    let id: String
    @Binding var order: [String]
    @Binding var dragging: String?
    var dropped: () -> Void = {}

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != id, let from = order.firstIndex(of: d), let to = order.firstIndex(of: id) else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        dropped()
        return true
    }
}

/// let go anywhere else: it stays where it last was, rather than sitting there faded
struct SettleDrop: DropDelegate {
    @Binding var dragging: String?
    func validateDrop(info: DropInfo) -> Bool { dragging != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

// MARK: Up next

/// What you're on, then the shelf (the owner's pick, 1A): one card for what's moving, one row
/// of filters, then the covers.
struct UpNextShelf: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var picked: Library.Filter = .out
    @State private var editing = false
    @State private var order: [String] = []
    @State private var dragging: String?
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

    var body: some View {
        let today = Stamp.today()
        let svc = model.services
        let mine: (String) -> Bool = { !svc.onMine($0).isEmpty }
        let on = Library.onNow(snap)
        // what you're on is in the card, so it isn't in the grid as well
        let all = shelf(today)
        let filters = Library.filters(all, today: today, onMine: mine)
        // a filter whose last title has gone gives way to the first that has any
        let now = filters.contains { $0.filter == picked } ? picked : filters.first?.filter ?? .out
        let rows = Library.filter(all, now, today: today, onMine: mine)
        let theirs = Library.theirScores(snap)
        VStack(alignment: .leading, spacing: 16) {
            OnCard(snap: snap, on: on)
            if all.isEmpty {
                ShelfEmpty(title: on.isEmpty ? "Nothing up next" : "Nothing after that",
                           text: "Everything you mean to get to goes here, whether it's out or still coming.",
                           symbol: "popcorn",
                           action: "Search for something") { model.open(.search) }
            } else {
                if editing { dock(all) } else {
                    ChipRow {
                        ForEach(filters, id: \.filter) { f in
                            Chip(text: "\(Self.name(f.filter)) · \(f.n)", on: f.filter == now, symbol: Self.symbol(f.filter)) { picked = f.filter; Haptics.tap() }
                        }
                    }
                }
                grid(rows, today: today, theirs: theirs)
                if all.contains(where: { mine($0.id) }) { JustWatchCredit() }
            }
            if !editing { SeriesNextView(snap: snap).padding(.top, 14).id("upnextmore") }
        }
        // a tap anywhere but a poster's × settles them, as on the Home Screen
        .contentShape(Rectangle())
        .onTapGesture { if editing { finish(all) } }
        .onDrop(of: [.text], delegate: SettleDrop(dragging: $dragging))
        .onDisappear { if editing { finish(all) } }
        .task(id: all.map(\.id).joined(separator: ",") + svc.mine.joined()) { await lookAtServices(all, today: today) }
    }

    private func shelf(_ today: String) -> [Work] { Library.upNext(snap, today: today).filter { snap.myNow($0.id) == nil } }

    static func name(_ f: Library.Filter) -> String {
        switch f { case .out: "Out now"; case .kind(let k): k.plural; case .mine: "On your services"; case .soon: "Coming" }
    }
    static func symbol(_ f: Library.Filter) -> String? { if case .kind(let k) = f { Symbols.kind(k) } else { nil } }

    /// where Up next streams, looked at again once a day; anything new on yours is said once
    private func lookAtServices(_ all: [Work], today: String) async {
        let region = Locale.current.region?.identifier ?? "AU"
        let fresh = await model.services.look(all, catalog: model.catalog, region: region, today: today)
        if fresh.count == 1 { model.say(Services.line(fresh[0].0.title, fresh[0].1)) }
        else if fresh.count > 1 { model.say("\(fresh.count) things in Up next just arrived on your services") }
    }

    private func dock(_ all: [Work]) -> some View {
        HStack {
            Text("Drag to move · × takes it out").font(K.sub).foregroundStyle(K.secondary)
            Spacer()
            Button("Done") { finish(all) }.buttonStyle(PillButtonStyle(wide: false))
        }
        .card(padding: 12)
        .padding(.horizontal, K.gutter)
    }

    private func grid(_ rows: [Work], today: String, theirs: [String: [Entry]]) -> some View {
        let byId = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = editing ? order.compactMap { byId[$0] } : rows
        return LazyVGrid(columns: cols, alignment: .leading, spacing: 18) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, w in
                cell(w, rows: rows, today: today, theirs: theirs[w.id] ?? [])
                    .modifier(Jiggle(on: editing))
                    .dealIn(i)
            }
        }
        .padding(.horizontal, K.gutter)
    }

    @ViewBuilder private func cell(_ w: Work, rows: [Work], today: String, theirs: [Entry]) -> some View {
        let c = UpNextCell(work: w, snap: snap, today: today, editing: editing, theirs: theirs) {
            Task { if await model.setUpNext(w, on: false, quiet: true) { model.say("Took it out of Up next") } }
            order.removeAll { $0 == w.id }
        }
        if editing {
            c.opacity(dragging == w.id ? 0.4 : 1)
                .onDrag { dragging = w.id; return NSItemProvider(object: w.id as NSString) }
                .onDrop(of: [.text], delegate: MoveDrop(id: w.id, order: $order, dragging: $dragging))
        } else {
            c.onTapGesture { model.open(.title(w)) }
                .onLongPressGesture(minimumDuration: 0.5) { startEditing(rows) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.open(.title(w)) }
                .accessibilityAction(named: "Log it") { model.openLog(LogTarget(work: w)) }
                .accessibilityAction(named: "Take it out of Up next") { Task { await model.setUpNext(w, on: false) } }
        }
    }

    private func startEditing(_ rows: [Work]) {
        order = rows.map(\.id)
        Haptics.done()
        withAnimation(.easeOut(duration: 0.2)) { editing = true }
    }

    /// the moved ones take the places the shown ones had, the rest stay put
    private func finish(_ all: [Work]) {
        let shown = Set(order)
        var next = order.makeIterator()
        let full = all.map(\.id).map { shown.contains($0) ? (next.next() ?? $0) : $0 }
        dragging = nil
        withAnimation(.easeOut(duration: 0.2)) { editing = false }
        Haptics.tap()
        if full != all.map(\.id) { Task { await model.arrangeUpNext(full) } }
    }
}

/// what's moving: what you're on, with the one tap that moves it along; then anything that's
/// just turned up on your services, and this week's episodes
struct OnCard: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    var on: [Now]
    @State private var episodes: [TVWeek.Row] = []
    @State private var whole = false

    private enum Line: Identifiable {
        case now(Now, Work), arrived(ServiceWatch.Arrival, Work), episode(TVWeek.Row)
        var id: String {
            switch self { case .now(let n, _): "now:" + n.workId; case .arrived(let a, _): "arrived:" + a.key; case .episode(let r): "ep:" + r.id }
        }
    }

    var body: some View {
        let lines = self.lines
        let shown = whole ? lines : Array(lines.prefix(3))
        // a stack, not a Group: an empty Group never appears, and then never asks for the episodes
        VStack(spacing: 0) {
            if !lines.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                        if i > 0 { Hairline().padding(.leading, 12).padding(.trailing, Flags.coverLight ? 12 : 0) }
                        row(l, lead: i == 0)
                    }
                    if lines.count > 3 {
                        Hairline().padding(.leading, 12).padding(.trailing, Flags.coverLight ? 12 : 0)
                        Button(whole ? "Show less" : "\(lines.count - 3) more") { withAnimation(.easeOut(duration: 0.2)) { whole.toggle() } }
                            .buttonStyle(.quiet).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .box()
            }
        }
        .task(id: snap.upNext.count + snap.mine.count + on.count) { episodes = await TVWeek.load(snap, catalog: model.catalog) }
    }

    private var lines: [Line] {
        let going = on.compactMap { n in (n.work ?? snap.work(n.workId)).map { Line.now(n, $0) } }
        let onIds = Set(on.map(\.workId))
        let news = model.services.news(upNext: Set(snap.upNext.map(\.workId)).subtracting(onIds), logged: { snap.logged($0) })
            .compactMap { a in snap.work(a.id).map { Line.arrived(a, $0) } }
        return going + news + episodes.filter { !onIds.contains($0.work.id) }.map { .episode($0) }
    }

    @ViewBuilder private func row(_ l: Line, lead: Bool) -> some View {
        switch l {
        case .now(let n, let w): going(n, w, lead: lead)
        case .arrived(let a, let w):
            line(w, sub: "Now on " + Services.name(a.svc)) {
                RowX(label: "Got it") { withAnimation { model.services.gotIt(a) } }
            }
        case .episode(let r):
            line(r.work, sub: TVWeek.label(r.episode)) {
                Text(TVWeek.when(r.gap)).font(.fit(size: 12, weight: .bold)).foregroundStyle(r.gap <= 0 ? K.onOrange : K.text).lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(r.gap <= 0 ? K.orange : K.raised))
            }
        }
    }

    private func going(_ n: Now, _ w: Work, lead: Bool) -> some View {
        let pr = RoomsKit.Progress.of(n.at, work: w)
        return HStack(spacing: 14) {
            Poster(work: w, width: lead ? 62 : 40, radius: lead ? 6 : 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(NowRow.kick(n, w, pr)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Text(w.title).font(.fit(size: lead ? 17 : 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                if let f = fraction(pr, w) { Meter(fraction: f, colour: K.orange, height: 4).frame(maxWidth: 140).padding(.top, 4) }
            }
            Spacer(minLength: 4)
            NowAction(now: n, work: w)
        }
        .padding(12)
        .task(id: w.id) { await SeasonsOf.shared.fetch(w, catalog: model.catalog) }
        .contentShape(Rectangle())
        .onTapGesture { model.open(.title(w)) }
        .contextMenu {
            Button { Task { await model.stopNow(w) } } label: { Label("Put it down", systemImage: "stop") }
        }
    }

    /// how far: what you said for a book, how much of the season for a show
    private func fraction(_ pr: RoomsKit.Progress?, _ w: Work) -> Double? {
        if let p = pr?.percent { return Double(p) / 100 }
        guard let s = pr?.season, let e = pr?.episode,
              let n = SeasonsOf.shared.of(w).first(where: { PartID($0.id)?.season == s })?.length, n > 0 else { return nil }
        return min(1, Double(e) / Double(n))
    }

    private func line<Trailing: View>(_ w: Work, sub: String, @ViewBuilder _ trailing: () -> Trailing) -> some View {
        HStack(spacing: 14) {
            Poster(work: w, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                Text(sub).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { model.open(.title(w)) }
    }
}

struct UpNextCell: View {
    @Environment(AppModel.self) private var model
    var work: Work
    var snap: Snapshot
    var today: String
    var editing: Bool
    /// what your people gave it, newest first
    var theirs: [Entry]
    var remove: () -> Void

    private var soon: Bool { (work.release ?? "") > today }
    @State private var lastAir: String?
    private var fresh: String? { soon ? nil : FreshTag.of(work, lastAir: lastAir, today: today) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            FlexPoster(work: work)
                .overlay(alignment: .topLeading) { corner }
                .overlay(alignment: .bottomLeading) {
                    // what kind it is, in the cut-out set
                    if !editing {
                        Cut(name: Symbols.kind(work.kind), size: 17).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.6))).padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) { tick }
            Text(work.title).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            Text(caption).font(.fit(size: 12)).foregroundStyle(soon ? K.orangeText : K.secondary).lineLimit(1)
            friends
        }
        .contentShape(Rectangle())
        .task(id: work.id) {
            // a show's latest episode, for "New episode" (asked once a day, as This week on TV is)
            if work.kind == .tv { lastAir = await AiringMemory.shared.airing(work, catalog: model.catalog, today: today)?.last?.air }
        }
    }

    @ViewBuilder private var corner: some View {
        if editing {
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 24, height: 24).background(Circle().fill(.white))
                    .contentShape(Circle().inset(by: -10))
            }
            .accessibilityLabel("Take it out of Up next")
            .padding(6)
        } else if let fresh {
            Text(fresh).lineLimit(1).minimumScaleFactor(0.7).font(.fit(size: 11, weight: .bold)).foregroundStyle(K.onOrange)
                .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(K.orange)).padding(6)
        } else if soon {
            Text("Soon").font(.fit(size: 11, weight: .bold)).foregroundStyle(K.onOrange)
                .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(K.orange)).padding(6)
        }
    }

    @ViewBuilder private var tick: some View {
        if !editing && !soon {
            Button { model.openLog(LogTarget(work: work)) } label: {
                // a star, not a tick: elsewhere a tick means it's on Up next
                Image(systemName: "star.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.6)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                    .contentShape(Circle().inset(by: -8))
            }
            .accessibilityLabel("Log \(work.title)")
            .padding(6)
        }
    }

    private var caption: String {
        if soon, let r = work.release { return "Coming " + Said.ahead(r) }
        if let n = snap.myNow(work.id) {
            return PersonNowCard.whereAt(RoomsKit.Progress.of(n.at, work: work), n.at).map { "On " + $0 } ?? "In the middle of"
        }
        if let k = model.services.onMine(work.id).first { return "on " + Services.name(k) }
        return [work.kind.label, work.year].compactMap { $0 }.joined(separator: " · ")
    }

    /// up to two of your people who've logged it, and what they gave it
    @ViewBuilder private var friends: some View {
        let es = Array(theirs.prefix(2))
        if !es.isEmpty {
            HStack(spacing: 6) {
                ForEach(es, id: \.id) { e in
                    HStack(spacing: 3) {
                        CharacterView(e.profile ?? snap.person(e.userId), size: FaceSize.small)
                        Text(Score.label(e.score)).font(.fit(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(K.secondary)
                    }
                }
            }
        }
    }
}

// MARK: Journal

/// The year across the top (the owner's pick, 2A): twelve bars, tap one to go to its month;
/// then the months, every cover with its day. Search, kinds and the list view sit behind one
/// button.
struct JournalShelf: View {
    @Environment(AppModel.self) private var model
    @Environment(\.jump) private var jump
    var snap: Snapshot
    @State private var kind: Kind?
    @State private var query = ""
    @State private var year: String?
    @State private var finding = false
    @AppStorage("journalGrid") private var asGrid = true

    var body: some View {
        let years = Library.years(snap)
        let asked = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let y = year.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? ""
        // a search looks through every year
        let months = Library.journal(snap, kind: kind, query: query, year: asked ? nil : y)
        VStack(alignment: .leading, spacing: 16) {
            if snap.mine.isEmpty && snap.myParts.isEmpty {
                ShelfEmpty(title: "Nothing in the diary yet",
                           text: "Every time you finish something it goes here, under the day you finished it.",
                           symbol: "chair",
                           action: "Log something you've finished") { model.open(.search) }
            } else if years.isEmpty {
                ShelfEmpty(title: "Nothing since you joined",
                           text: "What you'd finished before is in Ranked. What you finish from here on goes under its day.",
                           symbol: "chair",
                           action: "Log something you've finished") { model.open(.search) }
            } else {
                YearCard(bars: Library.bars(snap, year: y, kind: kind), years: years, finding: $finding, narrowed: kind != nil || asked,
                         pick: { year = $0 }, go: { jump($0) }, has: Set(months.map(\.id)))
                if finding { finder }
                if months.isEmpty {
                    Text(asked ? "Nothing matches." : "None in \(y).").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
                }
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(months) { m in MonthBlock(month: m, snap: snap, asGrid: asGrid, named: asked) }
                }
            }
        }
        .onAppear { if model.launch.screen == .journalfind { finding = true; kind = .film } }
        // a count tapped on your page: that kind, with the filters showing so it can be undone
        .onChange(of: model.journalAsk, initial: true) { _, k in
            guard let k else { return }
            kind = k; finding = true; model.journalAsk = nil
        }
    }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(K.secondary)
                TextField("", text: $query, prompt: Text("Find something in here").foregroundColor(K.tertiary))
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            }
            .keynoteField()
            .padding(.horizontal, K.gutter)
            HStack(spacing: 8) {
                ChipRow {
                    Chip(text: "All", on: kind == nil) { kind = nil; Haptics.tap() }
                    ForEach(Kind.allCases, id: \.self) { k in
                        Chip(text: k.plural, on: kind == k, symbol: Symbols.kind(k)) { kind = kind == k ? nil : k; Haptics.tap() }
                    }
                }
                Button { asGrid.toggle(); Haptics.tap() } label: {
                    Image(systemName: asGrid ? "list.bullet" : "square.grid.3x3").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(K.text).frame(width: 34, height: 34).background(Circle().fill(K.card))
                        .contentShape(Circle().inset(by: -5))
                }
                .accessibilityLabel(asGrid ? "Show as a list" : "Show as a grid")
                .padding(.trailing, K.gutter)
            }
        }
        .transition(.opacity)
    }
}

/// "17 finished in 2026" over a bar for each month; the arrows go to the years either side
struct YearCard: View {
    var bars: Library.YearBars
    var years: [String]
    @Binding var finding: Bool
    var narrowed: Bool
    var pick: (String) -> Void
    var go: (String) -> Void
    /// the months there's something to go to
    var has: Set<String>
    private static let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        let at = years.firstIndex(of: bars.year)
        let most = max(1, bars.months.max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("\(bars.total) in \(bars.year)").font(.fit(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                Spacer(minLength: 4)
                if years.count > 1 {
                    step("chevron.left", "The year before", at.flatMap { $0 + 1 < years.count ? years[$0 + 1] : nil })
                    step("chevron.right", "The year after", at.flatMap { $0 > 0 ? years[$0 - 1] : nil })
                }
                Button { Haptics.tap(); withAnimation(.easeOut(duration: 0.2)) { finding.toggle() } } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(finding || narrowed ? K.onPill : K.text)
                        .frame(width: 34, height: 34).background(Circle().fill(finding || narrowed ? K.pill : K.raised))
                        .contentShape(Circle().inset(by: -5))
                }
                .accessibilityLabel("Search and filter")
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { i in
                    let id = bars.year + String(format: "-%02d", i + 1), n = bars.months[i]
                    let now = id == String(Stamp.today().prefix(7))
                    Button { Haptics.tap(); go(id) } label: {
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(now && n > 0 ? K.orange : n > 0 ? K.secondary : K.hairlineStrong)
                                .frame(height: n > 0 ? 6 + 40 * CGFloat(n) / CGFloat(most) : 3)
                            Text(Self.letters[i]).font(.fit(size: 11, weight: .semibold)).foregroundStyle(now ? K.text : K.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .bottom)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!has.contains(id))
                    .accessibilityLabel("\(Said.month(id + "-01")), \(n) finished")
                }
            }
        }
        .buttonStyle(.plain)
        .card(padding: 16, ground: K.panel)
        .padding(.horizontal, K.gutter)
    }

    private func step(_ symbol: String, _ label: String, _ to: String?) -> some View {
        Button { if let to { Haptics.tap(); pick(to) } } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(to == nil ? K.tertiary : K.text)
                .frame(width: 34, height: 34).background(Circle().fill(K.raised))
                .contentShape(Circle().inset(by: -5))
        }
        .disabled(to == nil)
        .accessibilityLabel(label)
    }
}

struct MonthBlock: View {
    @Environment(AppModel.self) private var model
    var month: Library.Month
    var snap: Snapshot
    var asGrid: Bool
    /// says the year too, when a search has several of them together
    var named = false
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: named ? Said.month(month.id + "-01") : (Stamp.date(month.id + "-01")?.formatted(.dateTime.month(.wide)) ?? "")) {
                Text("\(month.logs.count)").font(K.sub).foregroundStyle(K.secondary)
            }
            if asGrid {
                LazyVGrid(columns: cols, alignment: .leading, spacing: 14) {
                    ForEach(month.logs) { l in tile(l) }
                }
                .padding(.horizontal, K.gutter)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(month.logs) { l in
                        JournalRow(log: l, snap: snap)
                            .contentShape(Rectangle())
                            .onTapGesture { open(l) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                    }
                }
            }
        }
    }

    private func tile(_ l: Library.Log) -> some View {
        let w = snap.work(l.workId) ?? l.entry.work
        let day = Int(l.entry.ratedOn.dropFirst(8).prefix(2)) ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            FlexPoster(work: w)
                .overlay(alignment: .topTrailing) {
                    if l.part == nil && Library.isAgain(l.entry, in: snap) {
                        Text("↻").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.65))).padding(5)
                    }
                }
            HStack(spacing: 4) {
                ScoreText(score: l.score, size: 12, colour: K.text)
                Text("· \(day)").font(.fit(size: 12)).monospacedDigit().foregroundStyle(K.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            if let part = l.part { Text(part).font(.fit(size: 11)).foregroundStyle(K.secondary).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .contentShape(Rectangle())
        .onTapGesture { open(l) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([w?.title, l.part, "\(Score.stars(l.score)) stars", Said.day(l.entry.ratedOn)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(l) }
    }

    /// a run of episodes goes to its show, where they all are
    private func open(_ l: Library.Log) {
        if l.count > 1, let w = snap.work(l.workId) { model.open(.title(w)) } else { model.open(.entry(l.entry)) }
    }
}

struct JournalRow: View {
    var log: Library.Log
    var snap: Snapshot

    var body: some View {
        let w = snap.work(log.workId) ?? log.entry.work
        let d = Stamp.date(log.entry.ratedOn)
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(d.map { "\(Calendar.current.component(.day, from: $0))" } ?? "").font(.fit(size: 20, weight: .bold)).monospacedDigit()
                Text(d?.formatted(.dateTime.weekday(.abbreviated)) ?? "").font(.fit(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
            }
            .lineLimit(1).foregroundStyle(K.text).frame(width: 34 * K.textScale)
            Poster(work: w, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(w?.title ?? "").font(K.row).foregroundStyle(K.text).lineLimit(1)
                Text(sub(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            ScoreText(score: log.score, size: 15, colour: K.secondary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
    }

    private func sub(_ w: Work?) -> String {
        var bits = [log.part ?? w?.kind.label, log.part == nil ? w?.year : nil].compactMap { $0 }
        if log.count == 1 && Library.isAgain(log.entry, in: snap) { bits.append("↻ again") }
        if log.entry.private == true { bits.append("just me") }
        if let dnf = Library.dnfWord(log.entry) { bits.append(dnf) }
        return bits.joined(separator: " · ")
    }
}

// MARK: Ranked

struct RankedShelf: View {
    @Environment(\.paper) private var paper
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @AppStorage("rankKind") private var kind = Kind.film

    var body: some View {
        let r = Library.ranked(snap, kind: kind)
        VStack(alignment: .leading, spacing: 16) {
            if snap.mine.isEmpty && snap.myParts.isEmpty {
                ShelfEmpty(title: "Nothing finished yet",
                           text: "Log something and it stands here, with its own cover on it. Up next is what you mean to get to; this is what you've finished.",
                           symbol: "crown",
                           action: "Log something") { model.open(.search) }
            } else {
                ChipRow {
                    ForEach(Kind.allCases, id: \.self) { k in
                        let n = Rank.seed(snap, kind: k).count
                        Chip(text: n > 0 ? "\(k.plural) · \(n)" : k.plural, on: kind == k, symbol: Symbols.kind(k)) { kind = k; Haptics.tap() }
                    }
                }
                if r.placed.isEmpty && r.unplaced.isEmpty {
                    ShelfEmpty(title: "No \(kind.plural.lowercased()) yet", text: "Log one and it takes its place here.", symbol: Symbols.kind(kind),
                               action: "Log \(Self.one(kind))") { model.open(.search) }
                } else {
                    if r.unplaced.isEmpty { hero(r.placed) } else { toPlace(r.unplaced) }
                    RankList(kind: kind, placed: r.placed, scores: Rank.scores(snap), snap: snap).id(kind)
                    if !r.unplaced.isEmpty, r.placed.count >= 2 { sharpenLink }
                }
            }
        }
        .task(id: snap.mine.count) { await model.seedRanks() }
    }

    /// "a film", "a show"
    static func one(_ k: Kind) -> String {
        switch k { case .film: "a film"; case .tv: "a show"; case .book: "a book"; case .game: "a game" }
    }

    private func hero(_ placed: [String]) -> some View {
        let top = placed.first.flatMap { model.work($0) }
        let word = Self.one(kind).split(separator: " ").last.map(String.init) ?? ""
        return ShelfHero(title: top.map { "\($0.title) is your number one \(word)." } ?? "Ranked",
                         sub: "\(placed.count) in order") {
            if placed.count >= 2 {
                Button("Sharpen") { Task { await model.sharpen(kind) } }.buttonStyle(PillButtonStyle(wide: false))
            }
        }
    }

    /// what isn't in your order yet leads, with one tap to place them all (the owner's pick, A)
    private func toPlace(_ ids: [String]) -> some View {
        let word = ids.count == 1 ? Self.one(kind).split(separator: " ").last.map(String.init) ?? "" : kind.plural.lowercased()
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(ids.count) \(word) to place").font(paper ? .fit(size: 22, weight: .bold) : .plain(size: 22, weight: .bold)).foregroundStyle(K.text)
                Text(ids.count == 1 ? "A few quick this-or-that questions" : "A few quick this-or-that questions each")
                    .font(K.sub).foregroundStyle(K.secondary)
            }
            HStack(spacing: -12) {
                ForEach(Array(ids.prefix(5).enumerated()), id: \.element) { i, id in
                    Poster(work: model.work(id), width: 46, radius: 5)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(K.card, lineWidth: 2))
                        .shadow(color: K.shade(0.5), radius: 6, y: 4)
                        .zIndex(Double(10 - i))
                }
                if ids.count > 5 {
                    Text("+\(ids.count - 5)").font(.fit(size: 14, weight: .bold)).foregroundStyle(K.secondary).padding(.leading, 22)
                }
            }
            Button(ids.count == 1 ? "Place it" : "Place them") { Task { await model.placeAll(kind) } }
                .buttonStyle(PillButtonStyle(wide: false))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
        .padding(.horizontal, K.gutter)
    }

    /// Sharpen, quiet under the list while there's placing to do
    private var sharpenLink: some View {
        Button("Sharpen your order") { Task { await model.sharpen(kind) } }
            .buttonStyle(.quiet).frame(maxWidth: .infinity).padding(.top, 4)
    }
}

/// Your order. Take a row by its grip, or hold it anywhere: it comes up under your finger, the
/// others close up and renumber as it passes them, the page moves when you reach its edge, and
/// it's saved where you let go. Held and let go without moving, it offers to place it again.
struct RankList: View {
    @Environment(AppModel.self) private var model
    var kind: Kind
    var placed: [String]
    var scores: [String: Double]
    var snap: Snapshot
    @State private var order: [String] = []
    @State private var held: String?
    /// the held row's top edge, from the top of the list
    @State private var top: CGFloat = 0
    /// where in the row your finger took it
    @State private var grab: CGFloat = 0
    @State private var from: CGFloat = 0
    @State private var travelled = false
    @State private var asking: String?
    /// goes up with each new hold, so one settling can't clear the next
    @State private var turn = 0
    static let row: CGFloat = 76

    var body: some View {
        let shown = order.isEmpty ? placed : order
        LazyVStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element) { i, id in
                RankRow(rank: i + 1, work: model.work(id), entry: snap.myEntry(id), score: scores[id])
                    .frame(height: Self.row)
                    .opacity(held == id ? 0 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { if let w = model.work(id) { model.open(.title(w)) } }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("rank:" + id)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Move up") { Task { await model.moveRank(kind, from: i, to: i - 1) } }
                    .accessibilityAction(named: "Move down") { Task { await model.moveRank(kind, from: i, to: i + 1) } }
                    .accessibilityAction(named: "Place it again") { Task { await model.placeRank(id, again: true) } }
            }
        }
        .background { RowHold(row: Self.row, began: took, moved: carried, ended: letGo) }
        .overlay(alignment: .top) {
            if let held, let i = shown.firstIndex(of: held) {
                RankRow(rank: i + 1, work: model.work(held), entry: snap.myEntry(held), score: scores[held])
                    .frame(height: Self.row)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(K.raised).padding(.horizontal, 8))
                    .shadow(color: K.shade(0.6), radius: 14, y: 8)
                    .offset(y: top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: placed, initial: true) { _, p in if held == nil { order = p } }
        .confirmationDialog(askingName, isPresented: askingOpen, titleVisibility: .visible) {
            if let id = asking {
                Button("Place it again") { Task { await model.placeRank(id, again: true) } }
                if let w = model.work(id) { Button("Open") { model.open(.title(w)) } }
            }
        } message: { Text("Placing it again asks a few quick this-or-that questions.") }
        .task(id: placed.count > 4) {
            // CI's picture of a row on its way up
            guard model.launch.screen == .rankdrag, placed.count > 4 else { return }
            took(Self.row * 3.5); try? await Task.sleep(for: .seconds(0.4)); carried(Self.row * 1.7)
        }
        if !placed.isEmpty {
            Text("Your order, best first · hold to move")
                .font(K.sub).foregroundStyle(K.tertiary).frame(maxWidth: .infinity).padding(.top, 14)
        }
    }

    private var askingName: String { asking.flatMap { model.work($0)?.title } ?? "" }
    private var askingOpen: Binding<Bool> { Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }) }

    private func took(_ y: CGFloat) {
        if order.isEmpty { order = placed }
        let i = Int(y / Self.row)
        guard y >= 0, order.indices.contains(i) else { return }
        turn += 1
        grab = y - CGFloat(i) * Self.row; from = y; travelled = false
        top = CGFloat(i) * Self.row
        held = order[i]
        Haptics.tap()
    }

    private func carried(_ y: CGFloat) {
        guard let held, let was = order.firstIndex(of: held) else { return }
        if abs(y - from) > 8 { travelled = true }
        top = y - grab
        let to = Library.slot(top: top, row: Self.row, count: order.count)
        guard to != was else { return }
        Haptics.tap()
        withAnimation(.easeOut(duration: 0.18)) { order = Library.moved(order, held, to: to) }
    }

    /// `cancelled` is a call coming in or the like: everything goes back as it was
    private func letGo(_ cancelled: Bool, _ byGrip: Bool) {
        guard let id = held else { return }
        if cancelled { withAnimation(.easeOut(duration: 0.18)) { order = placed; held = nil }; return }
        let mine = turn, new = order, i = order.firstIndex(of: id) ?? 0
        withAnimation(.easeOut(duration: 0.18)) { top = CGFloat(i) * Self.row } completion: { if turn == mine { held = nil } }
        if new != placed { Task { await model.saveRankOrder(kind, new) } }
        else if !travelled && !byGrip { asking = id }
    }
}

struct RankRow: View {
    @Environment(\.paper) private var paper
    var rank: Int
    var work: Work?
    var entry: Entry?
    var score: Double?

    var body: some View {
        HStack(spacing: 14) {
            Text("\(rank)").font(paper ? .fit(size: 20, weight: .bold) : .plain(size: 20, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(rank == 1 ? K.orangeText : K.secondary).frame(width: 30 * K.textScale)
            Poster(work: work, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(work?.title ?? "").font(paper ? K.row : .plain(size: 16, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                Text(sub).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let score { ScoreText(score: Int(score.rounded()), size: 15, colour: K.secondary) }
            Image(systemName: "line.3.horizontal").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.tertiary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
    }

    private var sub: String {
        var bits = [work?.year].compactMap { $0 }
        if let e = entry, let dnf = Library.dnfWord(e) { bits.append(dnf) }
        return bits.joined(separator: " · ")
    }
}

/// "Which do you like more?": tap the one you like more
struct RankAskSheet: View {
    var ask: RankAsk

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Which do you like more?").font(K.title).foregroundStyle(K.text)
                Text(ask.sub).font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
            }
            .padding(.top, 28)
            HStack(alignment: .top, spacing: 16) {
                side(ask.first, .first)
                Text("or").font(K.sub).foregroundStyle(K.tertiary).padding(.top, 100)
                side(ask.second, .second)
            }
            Button(ask.skip) { ask.answer(.skip) }.buttonStyle(.quiet).padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .frame(maxWidth: .infinity)
        .background(K.ground)
    }

    private func side(_ w: Work, _ a: RankAnswer) -> some View {
        Button { Haptics.tap(); ask.answer(a) } label: {
            VStack(spacing: 8) {
                Poster(work: w, width: 140)
                Text(w.title).font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.center)
                Text(w.year ?? "").font(K.sub).foregroundStyle(K.secondary)
            }
            .frame(width: 140)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("I like \(w.title) more")
    }
}
