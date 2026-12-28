import SwiftUI
import RoomsKit

// LISTS. It opens on the run you're closest to finishing, then what your people have made
// lately, then yours, then ones picked from what you've rated, then the popular ones. Every list says how far through it
// you are. A list's page shows what you gave each thing, or + Up next, and can put
// everything you haven't seen on Up next at once (renderListsTab, listRecs, lrowHTML,
// lrecHTML, openThemeList and openCurated in index.html).

struct ListsTab: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @State private var query = ""
    @State private var newTitle = ""
    @State private var looking = false

    var body: some View {
        @Bindable var model = model
        let pool = model.listPool
        let q = query.trimmingCharacters(in: .whitespaces)
        let finish = finishing(pool)
        VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 12) {
                if q.isEmpty, let finish { FinishCard(list: finish.list, next: finish.next, snap: snap) }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(K.secondary)
                    TextField("", text: $query, prompt: Text("Search runs or titles").foregroundStyle(K.tertiary))
                        .font(K.body).foregroundStyle(K.text).tint(K.orange).autocorrectionDisabled().submitLabel(.search)
                    if looking { ProgressView().controlSize(.small).tint(K.secondary) }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(K.tertiary) }
                            .accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
            }
            .padding(.horizontal, K.gutter)

            if !q.isEmpty {
                let hits = pool.filter { Lists.matches($0, query, in: snap) }
                if !hits.isEmpty { ListRows(lists: hits, snap: snap) }
                else if !looking { Text("No runs like that yet.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter) }
            } else {
                Sections(pool: pool, snap: snap, leading: finish?.list.id) { model.makingRun = true }
            }
        }
        // the ones already here show at once; anybody else's by that name come after
        .task(id: q) {
            guard q.count >= 2 else { looking = false; return }
            looking = true
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.findRuns(q)
            if !Task.isCancelled { looking = false }
        }
        .alert("A new run", isPresented: $model.makingRun) {
            TextField("Two hours or less", text: $newTitle)
            Button("Make it") { Task { if let l = await model.newList(newTitle) { model.open(.list(l.id)) } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What's it of? Heist films, books for a long flight, the ones that made you cry. Anyone on Print Run can see it.")
        }
        .onChange(of: model.makingRun) { _, on in if on { newTitle = "" } }
        .onAppear { if model.launch.screen == .newlist { model.makingRun = true } }
    }

    private func finishing(_ pool: [ListCard]) -> (list: ListCard, next: Work)? {
        guard let l = Lists.toFinish(snap, pool: pool), let id = l.next(snap), let w = model.work(id) else { return nil }
        return (l, w)
    }
}

/// the run you're closest to finishing, with the next thing on it (the owner's pick, 1A)
struct FinishCard: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var next: Work
    var snap: Snapshot

    var body: some View {
        let seen = list.seen(snap), n = list.items.count, left = n - seen
        let waiting = snap.inUpNext(next.id)
        Button { model.open(.list(list.id)) } label: {
            HStack(alignment: .top, spacing: 14) {
                Poster(work: next, width: 96, radius: 9)
                VStack(alignment: .leading, spacing: 5) {
                    Text(left == 1 ? "One to go in" : "\(left) to go in").font(K.sub).foregroundStyle(K.secondary)
                    Text(list.title).font(.fit(size: 17, weight: .bold)).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if !list.curated && list.owner != snap.me.id { CharacterView(snap.person(list.owner), size: FaceSize.small) }
                        Text("Next is \(next.title)").font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    Meter(fraction: Double(seen) / Double(max(1, n))).padding(.top, 3)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 144, alignment: .top)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomLeading) {
            Button(waiting ? "On Up next" : "+ Up next") { Task { await model.setUpNext(next, on: !waiting, quiet: true) } }
                .buttonStyle(UpNextChipStyle(on: waiting))
                .padding(.leading, 14 + 96 + 14).padding(.bottom, 14)
                .accessibilityLabel(waiting ? "Take \(next.title) off Up next" : "Put \(next.title) on Up next")
        }
    }
}

/// a run shows once down the page: the one at the top isn't in your people's, and theirs
/// aren't picked for you as well. Yours always has all of yours
private struct Sections: View {
    var pool: [ListCard]
    var snap: Snapshot
    /// the run on the card at the top
    var leading: String?
    var make: () -> Void

    var body: some View {
        let friends = snap.friendIds
        let mine = pool.filter { $0.owner == snap.me.id || $0.saved }
        let people = Lists.fromPeople(snap, pool: pool).filter { $0.id != leading && !$0.saved }
        let had = Set(people.map(\.id) + mine.map(\.id) + [leading].compactMap { $0 })
        let recs = Lists.recs(snap, pool: pool).filter { !had.contains($0.id) }
        let recIds = Set(recs.map(\.id))
        let popular = Array(pool.filter { $0.src == .popular && !recIds.contains($0.id) && !had.contains($0.id) && !friends.contains($0.owner)
            && $0.owner != snap.me.id && !$0.items.isEmpty && !$0.ended() }.prefix(8))
        VStack(alignment: .leading, spacing: 30) {
            if !people.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionHead("From your people")
                    ListRows(lists: people, snap: snap) { l in
                        let n = Lists.addedThisWeek(l)
                        return n > 0 ? "added \(n) this week" : nil
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHead(title: "Yours") { if !mine.isEmpty { Text("\(mine.count)").font(K.sub).foregroundStyle(K.secondary) } }
                if mine.isEmpty {
                    Button("+ Make your first run", action: make)
                        .font(K.row).foregroundStyle(K.text)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous)
                            .strokeBorder(K.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .padding(.horizontal, K.gutter).padding(.top, 6)
                } else {
                    ListRows(lists: mine, snap: snap) { $0.saved ? "saved" : nil }
                }
            }
            if !recs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHead("Picked for you")
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 14) { ForEach(recs) { RecCard(rec: $0, snap: snap) } }
                            .padding(.horizontal, K.gutter)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            if !popular.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionHead("Popular")
                    ListRows(lists: popular, snap: snap)
                }
            }
        }
    }
}

/// covers fanned out, the first on top
struct ListFan: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var width: CGFloat = 44

    var body: some View {
        let ws = list.workIds.prefix(4).compactMap { model.work($0) }
        ZStack(alignment: .leading) {
            if ws.isEmpty {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(K.raised)
                    .frame(width: width, height: width * 1.5)
                    .overlay { Image(systemName: "plus").font(.system(size: width * 0.3, weight: .bold)).foregroundStyle(K.secondary) }
            }
            ForEach(Array(ws.enumerated().reversed()), id: \.offset) { i, w in
                Poster(work: w, width: width, radius: width / 8)
                    .rotationEffect(.degrees(Double(i) * 4))
                    .offset(x: CGFloat(i) * width * 0.32)
                    .shadow(color: .black.opacity(0.5), radius: 4, x: 2)
            }
        }
        .frame(width: width * (1 + 0.32 * 3) + 4, height: width * 1.5 + 6, alignment: .leading)
        .accessibilityHidden(true)
    }
}

struct ListRows: View {
    var lists: [ListCard]
    var snap: Snapshot
    var extra: (ListCard) -> String? = { _ in nil }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(lists) { l in
                ListRowView(list: l, snap: snap, extra: extra(l))
                if l.id != lists.last?.id { Hairline().padding(.leading, K.gutter + 100) }
            }
        }
    }
}

/// a list as a row: its covers, its name, who made it and how far through you are
struct ListRowView: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var snap: Snapshot
    var extra: String?
    /// inside a sheet's own stack: pushed there rather than opening a new sheet
    var push = false

    var body: some View {
        if push {
            NavigationLink(value: ListRef(id: list.id)) { row }.buttonStyle(.plain)
        } else {
            Button { model.open(.list(list.id)) } label: { row }.buttonStyle(.plain)
        }
    }

    private var row: some View {
        let n = list.items.count, seen = list.seen(snap)
        let bit = extra ?? (n > 0 && seen == n ? "finished" : seen > 0 ? "\(n - seen) to go" : "\(n) \(n == 1 ? "thing" : "things")")
        return HStack(spacing: 16) {
            ListFan(list: list, width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title).font(K.row).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    if !list.curated && list.owner != snap.me.id { CharacterView(snap.person(list.owner), size: FaceSize.small) }
                    Text("\(list.by(snap)) · \(bit)").font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// a recommended list: big covers, why, and how far through
struct RecCard: View {
    @Environment(AppModel.self) private var model
    var rec: ListRec
    var snap: Snapshot

    var body: some View {
        let l = rec.list
        Button { model.open(.list(l.id)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                ListFan(list: l, width: 66).padding(.top, 4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(l.title).font(K.row).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(height: 42, alignment: .topLeading)
                    HStack(spacing: 6) {
                        if !l.curated { CharacterView(snap.person(l.owner), size: FaceSize.small) }
                        Text(l.curated ? "picked by Print Run" : "by \(l.by(snap))").font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    Text(rec.why).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.likely).lineLimit(2)
                        .multilineTextAlignment(.leading).frame(height: 34, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Meter(fraction: Double(rec.seen) / Double(max(1, rec.count)))
                    Text("seen \(rec.seen) of \(rec.count)").font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.secondary)
                }
            }
            .padding(14)
            .frame(width: 232, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
        }
        .buttonStyle(.plain)
    }
}

// MARK: a list's page

struct ListPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pushed) private var pushed
    var listId: String
    @State private var busy = false
    @State private var editing = false
    @State private var looked = false
    /// how many get a card; any more are rows under them
    static let cards = 12

    var body: some View {
        if let s = model.snapshot, let l = model.list(listId) {
            Group {
                if editing { RunEditor(list: l, snap: s) { editing = false } } else { page(l, s) }
            }
            .interactiveDismissDisabled(editing)
            .navigationBarBackButtonHidden(editing)
            .toolbar {
                // opened on its own, the way out is a chevron like everywhere else
                if !editing && !pushed {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Close")
                    }
                }
            }
            .onAppear { if model.launch.screen == .runedit && listId == "tl3" { editing = true } }
        } else if looked {
            Text("That run isn't there any more").font(K.body).foregroundStyle(K.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // a stranger's, or one from a link: it isn't in what the app loaded
            ProgressView().tint(K.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { await model.fetchRun(listId); looked = true }
        }
    }

    private func page(_ l: ListCard, _ s: Snapshot) -> some View {
        let owner = l.owner == s.me.id
        let rooms = Set(s.roomMembers.map(\.userId))
        let canAdd = !l.curated && (owner || (l.open && rooms.contains(l.owner)))
        let unseen = l.unseen(s)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ListHead(list: l, snap: s) { editing = true }
                let takeOff: (ThemeListItem) -> Bool = { owner || ($0.addedBy == s.me.id && !l.curated) }
                if !l.items.isEmpty {
                    RunCards(list: l, snap: s, items: Array(l.items.prefix(Self.cards)), canTakeOff: takeOff)
                }
                VStack(spacing: 0) {
                    if l.items.isEmpty {
                        Text(canAdd ? "Nothing on it yet. Search below to add the first one." : "Nothing on it yet.")
                            .font(K.sub).foregroundStyle(K.secondary).padding(.vertical, 20)
                    }
                    // the whole run again as rows under the cards, without covers
                    ForEach(Array(l.items.enumerated()), id: \.element.workId) { n, item in
                        if let w = model.work(item.workId) {
                            ListItemRow(list: l, item: item, work: w, rank: n + 1, snap: s, canTakeOff: takeOff(item))
                        }
                    }
                }
                if canAdd { RunAdder { w in await model.addToList(l, w) } }
                VStack(spacing: 10) {
                    if !unseen.isEmpty {
                        Button("Add \(unseen.count) unseen to Up next") {
                            busy = true
                            Task { await model.addUnseen(unseen); busy = false }
                        }
                        .buttonStyle(PillButtonStyle()).disabled(busy)
                    }
                    if l.curated {
                        Button("Save it to my runs") {
                            busy = true
                            Task { if let t = await model.saveCurated(l) { model.front = .list(t.id) }; busy = false }
                        }
                        .buttonStyle(GreyPillButtonStyle()).disabled(busy)
                    }
                }
                .padding(.horizontal, K.gutter)
            }
            .padding(.top, 24).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(K.ground)
    }
}

/// search, then tap to put it on (the list's own search in openThemeList)
struct RunAdder: View {
    @Environment(AppModel.self) private var model
    var add: (Work) async -> Void
    @State private var term = ""
    @State private var hits: [Work] = []
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus.magnifyingglass").foregroundStyle(K.secondary)
                TextField("", text: $term, prompt: Text("Add something to it").foregroundStyle(K.tertiary))
                    .font(K.body).foregroundStyle(K.text).tint(K.orange).autocorrectionDisabled().submitLabel(.search)
                if searching { ProgressView().controlSize(.small).tint(K.secondary) }
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
            ForEach(hits.prefix(6)) { w in
                Button {
                    Task { await add(w); term = ""; hits = [] }
                } label: {
                    HomeRow(work: w, sub: [w.kind.label, w.year, w.creator].compactMap { $0 }.joined(separator: " · ")) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundStyle(.white)
                    }
                    .padding(.horizontal, -K.gutter)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, K.gutter)
        .task(id: term) {
            let t = term.trimmingCharacters(in: .whitespaces)
            guard t.count >= 2 else { hits = []; searching = false; return }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            searching = true
            let r = await model.catalog.search(t, kinds: Kind.allCases)
            searching = false
            if !Task.isCancelled { hits = r.hits.filter { !$0.isPart } }
        }
    }
}

/// the list's name, who made it, its note, ♥ and Save, and how far through you are
struct ListHead: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var snap: Snapshot
    var edit: () -> Void
    @State private var reporting = false

    var body: some View {
        let l = list
        let owner = l.owner == snap.me.id
        let n = l.items.count, seen = l.seen(snap)
        let liked = l.likes.contains(snap.me.id)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                ListFan(list: l, width: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text(l.title).font(K.title).foregroundStyle(K.text).lineLimit(3)
                    if !l.curated && !owner {
                        // the maker, and their page
                        NavigationLink(value: PersonRef(id: l.owner)) {
                            HStack(spacing: 6) {
                                CharacterView(snap.person(l.owner), size: FaceSize.small)
                                Text(snap.person(l.owner)?.handle ?? "someone").font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(K.tertiary)
                            }
                            .contentShape(Rectangle().inset(by: -8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(snap.person(l.owner)?.handle ?? "Their") page")
                    }
                    Text(byLine(owner: owner, n: n)).font(K.sub).foregroundStyle(K.secondary)
                }
            }
            if let note = l.note, !note.isEmpty {
                Text(note).font(.fit(size: 16, weight: .medium)).italic().foregroundStyle(K.text)
            }
            if !l.curated && !owner {
                HStack(spacing: 10) {
                    Button { Task { await model.likeList(l, on: !liked) } } label: {
                        Label("\(l.likes.count)", systemImage: liked ? "heart.fill" : "heart")
                    }
                    .buttonStyle(UpNextChipStyle(on: !liked)).tint(liked ? K.orange : nil)
                    .accessibilityLabel(liked ? "Liked, \(l.likes.count)" : "Like, \(l.likes.count)")
                    Button(l.saved ? "Saved" : "Save") { Task { await model.saveList(l, on: !l.saved) } }
                        .buttonStyle(UpNextChipStyle(on: l.saved))
                    share(l)
                    Spacer(minLength: 0)
                    Menu {
                        Button { reporting = true } label: { Label("Report this run", systemImage: "flag") }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.secondary)
                            .frame(width: 44, height: 32).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More")
                }
            } else if owner {
                HStack(spacing: 10) {
                    Button("Edit") { Haptics.tap(); edit() }.buttonStyle(UpNextChipStyle(on: false))
                    share(l)
                    if !l.likes.isEmpty {
                        Label("\(l.likes.count)", systemImage: "heart.fill").font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
                            .accessibilityLabel("\(l.likes.count) \(l.likes.count == 1 ? "person likes" : "people like") it")
                    }
                }
            }
            if n > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    (Text("You've got to ") + Text("\(seen)").bold().foregroundColor(K.text) + Text(" of \(n)"))
                        .font(K.sub).foregroundStyle(K.secondary)
                    Meter(fraction: Double(seen) / Double(n), height: 5)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(K.card))
        .padding(.horizontal, K.gutter)
        .sheet(isPresented: $reporting) {
            ReportSheet(id: l.owner, who: snap.person(l.owner)?.handle ?? "them", what: "this run", list: l.id)
        }
    }

    @ViewBuilder private func share(_ l: ListCard) -> some View {
        if let url = DeepLink.link(run: l.id) {
            ShareLink(item: url, message: Text("\(l.title), on Print Run")) { Text("Share") }
                .buttonStyle(UpNextChipStyle(on: true))
        }
    }

    private func byLine(owner: Bool, n: Int) -> String {
        let l = list
        var bits = [l.curated ? "Picked by Print Run" : owner ? "Your run" : nil, "\(n) \(n == 1 ? "thing" : "things")"].compactMap { $0 }
        if l.open { bits.append(owner ? "your rooms can add" : "their rooms can add") }
        if let due = l.due { bits.append(due < Stamp.today() ? "ended \(dayMonth(due))" : "ends \(dayMonth(due))") }
        return bits.joined(separator: " · ")
    }
}

/// one thing on a list: your score if you've logged it, else + Up next
struct ListItemRow: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var item: ThemeListItem
    var work: Work
    var rank: Int?
    var snap: Snapshot
    var canTakeOff: Bool

    var body: some View {
        let mine = snap.myScore(work.id)
        let added = addedBy()
        NavigationLink(value: work) {
            HStack(spacing: 14) {
                if let rank { RunNumber(number: rank, seen: snap.logged(work.id), numbered: list.numbered) } else { Poster(work: work, width: 44, radius: 5) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                    Text(subline(added))
                        .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                trailing(mine)
            }
            .padding(.horizontal, K.gutter).padding(.vertical, rank == nil ? 8 : 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canTakeOff {
                Button(role: .destructive) { Task { await model.removeFromList(list, work.id) } } label: {
                    Label(list.owner == snap.me.id ? "Take it off" : "Take mine off", systemImage: "minus.circle")
                }
            }
        }
    }

    /// who put it on, when it wasn't the list's maker
    private func addedBy() -> String? {
        guard let by = item.addedBy, by != list.owner else { return nil }
        if by == snap.me.id { return "you" }
        return snap.person(by)?.handle
    }

    private func subline(_ added: String?) -> String {
        var bits: [String] = [work.kind.label]
        if let y = work.year { bits.append(y) }
        if let a = added { bits.append("added by \(a)") }
        return bits.joined(separator: " · ")
    }

    @ViewBuilder private func trailing(_ mine: Int) -> some View {
        if mine > 0 { ScoreText(score: mine, size: 15) }
        else if snap.logged(work.id) { Text("Logged").font(K.caption).foregroundStyle(K.secondary) }
        else if snap.inUpNext(work.id) { Text("up next").font(K.caption).foregroundStyle(K.secondary) }
        else {
            Button("+ Up next") { Task { await model.setUpNext(work, on: true, quiet: true) } }
                .buttonStyle(UpNextChipStyle(on: false))
        }
    }
}
