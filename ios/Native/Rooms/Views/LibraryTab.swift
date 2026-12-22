import SwiftUI
import UniformTypeIdentifiers
import RoomsKit

// Library: Up next (what you mean to get to), Journal (everything you've finished, by
// month) and Ranked (your own order, per kind). From renderShelf, paintDiary and
// cabinetRows in index.html; what each one reads is in RoomsKit's Library and Rank.

struct LibraryTab: View {
    var snap: Snapshot
    @AppStorage("shelf") private var shelf = Shelf.upNext

    enum Shelf: String, CaseIterable { case upNext = "Up next", journal = "Journal", ranked = "Ranked" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(subline).font(K.sub).foregroundStyle(K.secondary)
                .padding(.horizontal, K.gutter).padding(.top, -12)
            Picker("", selection: $shelf.animation(.easeOut(duration: 0.2))) {
                ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, K.gutter)
            .onChange(of: shelf) { _, _ in Haptics.tap() }

            switch shelf {
            case .upNext: UpNextShelf(snap: snap)
            case .journal: JournalShelf(snap: snap)
            case .ranked: RankedShelf(snap: snap)
            }
        }
    }

    private var subline: String {
        switch shelf {
        case .upNext: return "Everything you mean to get to"
        case .journal:
            let year = String(Stamp.today().prefix(4))
            let n = snap.mine.filter { $0.ratedOn.hasPrefix(year) && $0.context?["before"]?.bool != true }.count
            return "\(n) finished this year"
        case .ranked: return "Your order, best first"
        }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(K.text).fixedSize(horizontal: false, vertical: true)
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

// MARK: Up next

struct UpNextShelf: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var kind: Kind?
    @State private var when: Library.When = .all
    @State private var editing = false
    @State private var order: [String] = []
    @State private var dragging: String?
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        let today = Stamp.today()
        let all = Library.upNext(snap, today: today)
        let svc = model.services
        let rows = Library.filter(all, kind: kind, when: when, in: snap, today: today, onMine: { !svc.onMine($0).isEmpty })
        VStack(alignment: .leading, spacing: 16) {
            if all.isEmpty {
                ShelfEmpty(title: "Nothing up next",
                           text: "Everything you meant to get to, in one place — out now or still coming. Tap a medium above, or search for it.",
                           symbol: "popcorn",
                           action: "Search for something") { model.open(.search) }
            } else {
                hero(rows, today: today)
                filters(all, today: today)
                if editing { dock(all) }
                grid(rows, today: today)
                if rows.isEmpty {
                    VStack(spacing: 12) {
                        Cut(name: "qmark", size: 44).foregroundStyle(K.secondary)
                        Text("Nothing here with these filters.").font(K.sub).foregroundStyle(K.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
            }
            if !editing { UpNextMoreView(snap: snap).padding(.top, 14).id("upnextmore") }
        }
        // a tap anywhere but a poster's × settles them, as on the Home Screen
        .contentShape(Rectangle())
        .onTapGesture { if editing { finish(all) } }
        .onDisappear { if editing { finish(all) } }
        .task(id: all.map(\.id).joined(separator: ",") + svc.mine.joined()) { await lookAtServices(all, today: today) }
    }

    /// where Up next streams, looked at again once a day; anything new on yours is said once
    private func lookAtServices(_ all: [Work], today: String) async {
        let region = Locale.current.region?.identifier ?? "AU"
        let fresh = await model.services.look(all, catalog: model.catalog, region: region, today: today)
        if fresh.count == 1 { model.say(Services.line(fresh[0].0.title, fresh[0].1)) }
        else if fresh.count > 1 { model.say("\(fresh.count) things in Up next just arrived on your services") }
        if when == .mine && model.services.mine.isEmpty { when = .all }
    }

    private func hero(_ rows: [Work], today: String) -> some View {
        let ready = rows.filter { !(($0.release ?? "") > today) }
        return ShelfHero(title: Library.headline(rows, kind: kind, in: snap, today: today)) {
            if ready.count >= 2 {
                Button("Pick one") { if let w = ready.randomElement() { model.open(.title(w)) } }
                    .buttonStyle(PillButtonStyle(wide: false))
            } else {
                Button("Find one") { model.open(.search) }.buttonStyle(PillButtonStyle(wide: false))
            }
        }
    }

    private func filters(_ all: [Work], today: String) -> some View {
        let on = all.filter { snap.myNow($0.id) != nil }.count
        let soon = all.filter { ($0.release ?? "") > today }.count
        let kinds = Kind.allCases.filter { k in all.contains { $0.kind == k } }
        return VStack(alignment: .leading, spacing: 8) {
            ChipRow {
                Chip(text: "Everything", on: kind == nil) { kind = nil; Haptics.tap() }
                ForEach(kinds, id: \.self) { k in
                    Chip(text: "\(k.plural) · \(all.filter { $0.kind == k }.count)", on: kind == k, symbol: Symbols.kind(k)) { kind = kind == k ? nil : k; Haptics.tap() }
                }
            }
            ChipRow {
                Chip(text: "All", on: when == .all) { when = .all; Haptics.tap() }
                Chip(text: "Out now", on: when == .out) { when = .out; Haptics.tap() }
                if on > 0 { Chip(text: "In the middle of · \(on)", on: when == .now) { when = .now; Haptics.tap() } }
                if soon > 0 { Chip(text: "Coming · \(soon)", on: when == .soon) { when = .soon; Haptics.tap() } }
                let mine = all.filter { !model.services.onMine($0.id).isEmpty }.count
                if mine > 0 { Chip(text: "On your services · \(mine)", on: when == .mine) { when = when == .mine ? .all : .mine; Haptics.tap() } }
            }
        }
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

    private func grid(_ rows: [Work], today: String) -> some View {
        let byId = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = editing ? order.compactMap { byId[$0] } : rows
        return LazyVGrid(columns: cols, alignment: .leading, spacing: 18) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, w in
                cell(w, today: today)
                    .modifier(Jiggle(on: editing))
                    .dealIn(i)
            }
        }
        .padding(.horizontal, K.gutter)
    }

    @ViewBuilder private func cell(_ w: Work, today: String) -> some View {
        let c = UpNextCell(work: w, snap: snap, today: today, editing: editing) {
            Task { if await model.setUpNext(w, on: false, quiet: true) { model.say("Took it out of Up next") } }
            order.removeAll { $0 == w.id }
        }
        if editing {
            c.opacity(dragging == w.id ? 0.4 : 1)
                .onDrag { dragging = w.id; return NSItemProvider(object: w.id as NSString) }
                .onDrop(of: [.text], delegate: MoveDrop(id: w.id, order: $order, dragging: $dragging))
        } else {
            c.onTapGesture { model.open(.title(w)) }
                .onLongPressGesture(minimumDuration: 0.5) { startEditing() }
        }
    }

    private func startEditing() {
        let today = Stamp.today()
        order = Library.filter(Library.upNext(snap, today: today), kind: kind, when: when, in: snap, today: today).map(\.id)
        Haptics.done()
        withAnimation(.easeOut(duration: 0.2)) { editing = true }
    }

    /// the moved ones take the places the shown ones had, the rest stay put
    private func finish(_ all: [Work]) {
        let shown = Set(order)
        var next = order.makeIterator()
        let full = all.map(\.id).map { shown.contains($0) ? (next.next() ?? $0) : $0 }
        withAnimation(.easeOut(duration: 0.2)) { editing = false }
        Haptics.tap()
        if full != all.map(\.id) { Task { await model.arrangeUpNext(full) } }
    }
}

struct UpNextCell: View {
    @Environment(AppModel.self) private var model
    var work: Work
    var snap: Snapshot
    var today: String
    var editing: Bool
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
                        Cut(name: Symbols.kind(work.kind), size: 20).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3).padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) { tick }
            Text(work.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            Text(caption).font(.system(size: 12)).foregroundStyle(soon ? K.orange : K.secondary).lineLimit(1)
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
            }
            .accessibilityLabel("Take it out of Up next")
            .padding(6)
        } else if let fresh {
            Text(fresh).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(K.orange)).padding(6)
        } else if soon {
            Text("Soon").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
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
        let es = theirs()
        if !es.isEmpty {
            HStack(spacing: 6) {
                ForEach(es, id: \.id) { e in
                    HStack(spacing: 3) {
                        CharacterView(e.profile ?? snap.person(e.userId), size: FaceSize.small)
                        Text(Score.label(e.score)).font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(K.secondary)
                    }
                }
            }
        }
    }

    private func theirs() -> [Entry] {
        var seen = Set<String>()
        return snap.feed.filter { $0.workId == work.id && $0.userId != snap.me.id && seen.insert($0.userId).inserted }.prefix(2).map { $0 }
    }
}

// MARK: Journal

struct JournalShelf: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var kind: Kind?
    @State private var query = ""
    @State private var limit = 120
    @AppStorage("journalGrid") private var asGrid = true

    var body: some View {
        let months = Library.journal(snap, kind: kind, query: query)
        let total = months.reduce(0) { $0 + $1.entries.count }
        VStack(alignment: .leading, spacing: 14) {
            if snap.mine.isEmpty {
                ShelfEmpty(title: "Nothing in the diary yet",
                           text: "Every time you finish something it goes here, under the day you finished it.",
                           symbol: "chair",
                           action: "Log something you've finished") { model.open(.search) }
            } else {
                bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(K.secondary)
                    TextField("", text: $query, prompt: Text("Find something in here").foregroundColor(K.tertiary))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                .keynoteField()
                .padding(.horizontal, K.gutter)
                if months.isEmpty {
                    Text("Nothing matches.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
                }
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(cut(months)) { m in
                        MonthBlock(month: m, snap: snap, asGrid: asGrid)
                    }
                }
                if total > limit {
                    Button("Show more · \(total - limit) earlier") { limit += 120 }
                        .buttonStyle(.greyPill).padding(.horizontal, K.gutter)
                }
            }
        }
    }

    private var bar: some View {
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
            }
            .accessibilityLabel(asGrid ? "Show as a list" : "Show as a grid")
            .padding(.trailing, K.gutter)
        }
    }

    /// the first `limit` entries, still by month
    private func cut(_ months: [Library.Month]) -> [Library.Month] {
        var left = limit, out: [Library.Month] = []
        for m in months where left > 0 {
            out.append(Library.Month(id: m.id, entries: Array(m.entries.prefix(left))))
            left -= m.entries.count
        }
        return out
    }
}

struct MonthBlock: View {
    @Environment(AppModel.self) private var model
    var month: Library.Month
    var snap: Snapshot
    var asGrid: Bool
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: Said.month(month.id + "-01")) {
                Text("\(month.entries.count)").font(K.sub).foregroundStyle(K.secondary)
            }
            if asGrid {
                LazyVGrid(columns: cols, alignment: .leading, spacing: 14) {
                    ForEach(month.entries) { e in
                        VStack(alignment: .leading, spacing: 4) {
                            FlexPoster(work: e.work ?? snap.work(e.workId))
                            ScoreText(score: e.score, size: 12, colour: K.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { model.open(.entry(e)) }
                    }
                }
                .padding(.horizontal, K.gutter)
            } else {
                VStack(spacing: 0) {
                    ForEach(month.entries) { e in
                        JournalRow(entry: e, snap: snap)
                            .contentShape(Rectangle())
                            .onTapGesture { model.open(.entry(e)) }
                    }
                }
            }
        }
    }
}

struct JournalRow: View {
    var entry: Entry
    var snap: Snapshot

    var body: some View {
        let w = entry.work ?? snap.work(entry.workId)
        let d = Stamp.date(entry.ratedOn)
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(d.map { "\(Calendar.current.component(.day, from: $0))" } ?? "").font(.system(size: 20, weight: .bold)).monospacedDigit()
                Text(d?.formatted(.dateTime.weekday(.abbreviated)) ?? "").font(.system(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
            }
            .foregroundStyle(K.text).frame(width: 34)
            Poster(work: w, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(w?.title ?? "").font(K.row).foregroundStyle(K.text).lineLimit(1)
                Text(sub(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            ScoreText(score: entry.score, size: 15, colour: K.secondary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
    }

    private func sub(_ w: Work?) -> String {
        var bits = [w?.kind.label, w?.year].compactMap { $0 }
        if Library.isAgain(entry, in: snap) { bits.append("↻ again") }
        if entry.private == true { bits.append("just me") }
        if let dnf = Library.dnfWord(entry) { bits.append(dnf) }
        return bits.joined(separator: " · ")
    }
}

// MARK: Ranked

struct RankedShelf: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @AppStorage("rankKind") private var kind = Kind.film
    @State private var order: [String] = []
    @State private var dragging: String?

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
                    rows(r.placed)
                    if !r.unplaced.isEmpty, r.placed.count >= 2 { sharpenLink }
                }
            }
        }
        .task(id: snap.mine.count) { await model.seedRanks() }
        .onAppear { order = r.placed }
        .onChange(of: r.placed) { _, p in if dragging == nil { order = p } }
        .onChange(of: kind) { _, k in order = Library.ranked(snap, kind: k).placed }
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

    private func rows(_ placed: [String]) -> some View {
        let shown = order.isEmpty || Set(order) != Set(placed) ? placed : order
        return VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element) { i, id in
                RankRow(rank: i + 1, work: model.work(id), entry: snap.myEntry(id), score: Rank.scoreOf(snap, id))
                    .opacity(dragging == id ? 0.4 : 1)
                    .background(K.ground)
                    .contentShape(Rectangle())
                    .onTapGesture { if let w = model.work(id) { model.open(.title(w)) } }
                    .onDrag { order = shown; dragging = id; return NSItemProvider(object: id as NSString) }
                    .onDrop(of: [.text], delegate: MoveDrop(id: id, order: $order, dragging: $dragging) {
                        let k = kind, o = order
                        Task { await model.saveRankOrder(k, o) }
                    })
                    .contextMenu {
                        Button { Task { await model.placeRank(id, again: true) } } label: { Label("Place it again", systemImage: "arrow.up.arrow.down") }
                        if let w = model.work(id) { Button { model.open(.title(w)) } label: { Label("Open", systemImage: "arrow.up.right") } }
                    }
            }
            if !placed.isEmpty {
                Text("Your order, best first · hold to move")
                    .font(K.sub).foregroundStyle(K.tertiary).frame(maxWidth: .infinity).padding(.top, 14)
            }
        }
    }

    /// what isn't in your order yet leads, with one tap to place them all (the owner's pick, A)
    private func toPlace(_ ids: [String]) -> some View {
        let word = ids.count == 1 ? Self.one(kind).split(separator: " ").last.map(String.init) ?? "" : kind.plural.lowercased()
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(ids.count) \(word) to place").font(.system(size: 22, weight: .bold)).foregroundStyle(K.text)
                Text(ids.count == 1 ? "A few quick this-or-that questions" : "A few quick this-or-that questions each")
                    .font(K.sub).foregroundStyle(K.secondary)
            }
            HStack(spacing: -12) {
                ForEach(Array(ids.prefix(5).enumerated()), id: \.element) { i, id in
                    Poster(work: model.work(id), width: 46, radius: 5)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(K.card, lineWidth: 2))
                        .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
                        .zIndex(Double(10 - i))
                }
                if ids.count > 5 {
                    Text("+\(ids.count - 5)").font(.system(size: 14, weight: .bold)).foregroundStyle(K.secondary).padding(.leading, 22)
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

struct RankRow: View {
    var rank: Int
    var work: Work?
    var entry: Entry?
    var score: Double?

    var body: some View {
        HStack(spacing: 14) {
            Text("\(rank)").font(.system(size: 20, weight: .bold)).monospacedDigit()
                .foregroundStyle(rank == 1 ? K.orange : K.secondary).frame(width: 30)
            Poster(work: work, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(work?.title ?? "").font(K.row).foregroundStyle(K.text).lineLimit(1)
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
                Text(w.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.center)
                Text(w.year ?? "").font(K.sub).foregroundStyle(K.secondary)
            }
            .frame(width: 140)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("I like \(w.title) more")
    }
}
