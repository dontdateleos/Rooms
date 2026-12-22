import SwiftUI
import RoomsKit

// You (your character, counts, favourites, your lists, settings) and other people's pages,
// which read the same way. From renderYou, #ytChange, openProfile and profTaste in
// index.html. Both open in the front sheet, so a title, a list or a person pushes inside it.

/// where You goes inside its sheet
enum YouStop: Hashable { case settings, ai }

// MARK: You

struct YouPage: View {
    @Environment(AppModel.self) private var model
    @State private var picture: ShareWhat?
    @State private var naming = false
    @State private var newTitle = ""

    var body: some View {
        @Bindable var model = model
        if let s = model.snapshot {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    cover(s)
                    counts(s)
                    Button("Change your character") { model.picking = true }
                        .buttonStyle(.greyPill).padding(.horizontal, K.gutter)
                    if let y = Review.storyYear(today: Stamp.today()) {
                        Button { Haptics.tap(); model.yearStoryAt = nil; model.yearStory = y } label: {
                            HStack(spacing: 12) {
                                FinShape().fill(K.orange).frame(width: 22, height: 18)
                                Text("Your \(y) in review").font(K.row).foregroundStyle(K.text)
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
                        }
                        .buttonStyle(.plain).padding(.horizontal, K.gutter)
                    }
                    if ShareCards.week(s, today: Stamp.today()) != nil {
                        Button { Haptics.tap(); picture = .week } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(K.orange).frame(width: 22)
                                Text("Share your week").font(K.row).foregroundStyle(K.text)
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
                        }
                        .buttonStyle(.plain).padding(.horizontal, K.gutter)
                    }
                    favourites(s)
                    lists(s)
                    if model.service.isDemo {
                        Text("This is the demo. Nothing here is real or leaves the phone.")
                            .font(K.sub).foregroundStyle(K.tertiary).frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 20).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .background(K.ground)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $model.picking) { CharacterPicker(start: Blob(s.me)) }
            .sharePicture($picture)
            .task {
                guard model.launch.screen == .shareweek else { return }
                try? await Task.sleep(for: .seconds(1)); picture = .week
            }
            .alert("A new run", isPresented: $naming) {
                TextField("Two hours or less", text: $newTitle)
                Button("Make it") { Task { _ = await model.newList(newTitle) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("What's it of? Heist films, books for a long flight, the ones that made you cry.")
            }
        }
    }

    /// who you are, in your colour (youhero in index.html): your handle huge behind your
    /// character standing big, then the handle and what you say about yourself
    private func cover(_ s: Snapshot) -> some View {
        let c = Blob(s.me)
        let ink = c.headIsLight ? Color(hex: 0x151320) : .white
        return VStack(spacing: 4) {
            ZStack {
                Text(s.me.handle).font(.system(size: 140, weight: .black)).tracking(-6)
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1).minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity)
                    .offset(y: -34)
                CharacterView(character: c, size: FaceSize.big, poke: true)
                    .shadow(color: .black.opacity(0.3), radius: 16, y: 10)
                    .offset(y: 16)
            }
            .frame(height: 230)
            Text(s.me.handle).font(.system(size: 26, weight: .heavy)).foregroundStyle(ink)
            Text(RoomsKit.People.desk(s.mine)).font(K.sub).foregroundStyle(ink.opacity(0.6))
            if let bio = s.me.bio, !bio.isEmpty {
                Text(bio).font(K.body).foregroundStyle(ink.opacity(0.8)).multilineTextAlignment(.center).padding(.top, 2)
            }
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(hexString: c.headHex)))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(alignment: .topTrailing) {
            NavigationLink(value: YouStop.settings) {
                Image(systemName: "gearshape").font(.system(size: 17, weight: .semibold)).foregroundStyle(ink)
                    .frame(width: 38, height: 38).background(Circle().fill(ink.opacity(0.1)))
            }
            .accessibilityLabel("Settings")
            .padding(12)
        }
        .padding(.horizontal, K.gutter)
    }

    private func counts(_ s: Snapshot) -> some View {
        let t = RoomsKit.People.tally(s.mine)
        let order = Kind.allCases
        return HStack(spacing: 0) {
            ForEach(order, id: \.self) { k in
                VStack(spacing: 2) {
                    CountTo(n: t.first { $0.kind == k }?.count ?? 0).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                    Text(k.plural).font(K.sub).foregroundStyle(K.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .card(padding: 16)
        .padding(.horizontal, K.gutter)
    }

    @ViewBuilder private func favourites(_ s: Snapshot) -> some View {
        let favs = RoomsKit.People.favourites(s).compactMap { model.work($0) }
        if !favs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Favourites")
                HStack(alignment: .top, spacing: 12) {
                    ForEach(favs) { w in
                        NavigationLink(value: w) {
                            VStack(alignment: .leading, spacing: 5) {
                                FlexPoster(work: w)
                                Text("#1 " + (w.kind == .tv ? "show" : w.kind.label.lowercased())).font(K.caption).foregroundStyle(K.orange)
                                Text(w.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    ForEach(favs.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                }
                .padding(.horizontal, K.gutter)
            }
        }
    }

    private func lists(_ s: Snapshot) -> some View {
        let mine = s.themeLists.filter { $0.owner == s.me.id }.map { ListCard($0, in: s) }
        return VStack(alignment: .leading, spacing: 8) {
            SectionHead(title: "Your runs") {
                Button("+ New run") { newTitle = ""; naming = true }.buttonStyle(.quiet)
            }
            if mine.isEmpty {
                Text("Nothing yet.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            ForEach(mine) { l in ListRowView(list: l, snap: s, push: true) }
        }
    }
}

// MARK: your character

struct CharacterPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var start: Blob

    private var blob: Blob { start }
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    /// who in your rooms already has each character, so two of you don't look the same
    private var taken: [Int: String] {
        guard let s = model.snapshot else { return [:] }
        let mates = Set(s.roomMembers.map(\.userId)).subtracting([s.me.id])
        var out: [Int: String] = [:]
        for id in mates.sorted() {
            guard let p = s.people[id] else { continue }
            let h = Blob(p).head
            if out[h] == nil { out[h] = p.handle }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.quiet)
                Spacer()
                Text("Your character").font(K.row).foregroundStyle(K.text)
                Spacer()
                Button("Done") { let b = blob; dismiss(); Task { await model.saveCharacter(b) } }
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(K.orange)
            }
            .padding(.top, 18)
            CharacterView(character: blob, size: FaceSize.big, poke: true).id(blob.head)
            Text(taken[blob.head].map { "\(blob.headName) · \($0) in your room has this one" } ?? blob.headName)
                .font(K.sub).foregroundStyle(taken[blob.head] == nil ? K.secondary : K.orange)
            ScrollView {
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(Blob.heads.indices, id: \.self) { i in
                        let on = blob.head == i
                        Button { start = Blob.of(head: i); Haptics.tap() } label: {
                            VStack(spacing: 6) {
                                CharacterView(character: Blob.of(head: i), size: FaceSize.card)
                                    .overlay(Circle().strokeBorder(on ? .white : .clear, lineWidth: 3).padding(-4))
                                Text(taken[i] ?? Blob.heads[i]).font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(on ? K.text : taken[i] != nil ? K.orange : K.secondary).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(taken[i].map { "\(Blob.heads[i]), \($0) has this one" } ?? Blob.heads[i])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
    }
}

// MARK: Settings

struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @State private var handle = ""
    @State private var bio = ""
    @State private var said = ""
    @State private var saving = false
    @State private var push = false
    @State private var blocked: [Profile] = []
    @State private var closing = ""
    @State private var closeSaid = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                group("You") {
                    field("Handle") {
                        TextField("", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: handle) { _, h in if h.count > 24 { handle = String(h.prefix(24)) } }
                    }
                    field("A line under your name") {
                        TextField("", text: $bio, prompt: Text("watches too much, sleeps too little").foregroundColor(K.tertiary))
                            .onChange(of: bio) { _, b in if b.count > 80 { bio = String(b.prefix(80)) } }
                    }
                    HStack {
                        Button(saving ? "Saving" : "Save") { save() }.buttonStyle(PillButtonStyle(wide: false)).disabled(saving)
                        Text(said).font(K.sub).foregroundStyle(said == "Saved" ? K.secondary : K.orange)
                    }
                }
                group("What you subscribe to") {
                    Text("Up next shows what's on these, and tells you when something you mean to watch turns up on one.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    Wrap(spacing: 8) {
                        ForEach(Services.all, id: \.key) { s in
                            Chip(text: s.name, on: model.services.mine.contains(s.key)) { Haptics.tap(); model.services.toggle(s.key) }
                        }
                    }
                }
                group("Bring your log") {
                    Text("Your ratings from Letterboxd, Goodreads, Steam, TV Time or Trakt, matched and logged here.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    NavigationLink { ImportView() } label: {
                        Text("Import a log from another app").font(.system(size: 17, weight: .semibold)).foregroundStyle(K.text)
                            .frame(maxWidth: .infinity, minHeight: 50).background(Capsule().fill(K.raised))
                    }
                    .buttonStyle(.plain)
                }
                group("Your AI") {
                    Text("Let Grok, or any assistant that can make web requests, read your log and send you picks. Nothing changes until you say so.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    NavigationLink(value: YouStop.ai) {
                        HStack {
                            Text("Your AI").font(K.body).foregroundStyle(K.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
                        }
                        .card(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
                group("Notifications") {
                    Toggle(isOn: Binding(get: { push }, set: { on in Task { push = await model.setPush(on) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("When your people log something").font(K.body).foregroundStyle(K.text)
                            Text("And when someone reacts or replies to you").font(K.sub).foregroundStyle(K.secondary)
                        }
                    }
                    .tint(K.orange)
                    .card(padding: 14)
                }
                if !blocked.isEmpty {
                    group("Blocked · \(blocked.count)") {
                        VStack(spacing: 0) {
                            ForEach(blocked) { p in
                                HStack(spacing: 12) {
                                    CharacterView(p, size: FaceSize.row)
                                    Text(p.handle).font(K.row).foregroundStyle(K.text)
                                    Spacer()
                                    Button("Unblock") { Task { await model.unblock(p.id); await loadBlocked() } }.buttonStyle(.quiet)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                        .card(padding: 14)
                    }
                }
                group("About") {
                    VStack(alignment: .leading, spacing: 10) {
                        Link("Privacy policy", destination: URL(string: "https://dontdateleos.github.io/Rooms/privacy.html")!)
                        Link("Terms of use", destination: URL(string: "https://dontdateleos.github.io/Rooms/terms.html")!)
                        Link("Contact us", destination: URL(string: "mailto:support@thinkswim.com.au")!)
                    }
                    .font(K.body).tint(K.orange)
                    Text("Film and TV information and images from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.\nWhere to watch: availability from JustWatch, via TMDB.\nGame information and covers from IGDB.com.\nBook information and covers from Open Library.")
                        .font(K.sub).foregroundStyle(K.tertiary).fixedSize(horizontal: false, vertical: true)
                }
                group("Account") {
                    Button("Log out") { Task { await model.logOut() } }.buttonStyle(.greyPill)
                }
                group("Close your account") {
                    Text("Everything you've logged, your runs and your rooms go, and it can't be undone. Type your handle to be sure.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    TextField("", text: $closing, prompt: Text(model.me?.handle ?? "").foregroundColor(K.tertiary))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keynoteField()
                    Button("Delete my account") { close() }
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(Color(hex: 0xFF453A).opacity(canClose ? 1 : 0.3)))
                        .disabled(!canClose)
                    if !closeSaid.isEmpty { Text(closeSaid).font(K.sub).foregroundStyle(K.orange) }
                }
            }
            .padding(.horizontal, K.gutter).padding(.top, 60).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 12) {
                BackButton()
                Text("Settings").font(K.row).foregroundStyle(K.text)
            }
            .padding(.leading, 14).padding(.top, 6)
        }
        .onAppear {
            handle = model.me?.handle ?? ""
            bio = model.me?.bio ?? ""
            push = model.pushIsOn
        }
        .task { await loadBlocked() }
    }

    private var canClose: Bool {
        !closing.isEmpty && closing.lowercased().trimmingCharacters(in: .whitespaces) == model.me?.handle.lowercased()
    }

    private func loadBlocked() async {
        guard let me = model.me else { return }
        blocked = (try? await model.service.blocked(userId: me.id)) ?? []
    }

    private func save() {
        let h = handle.lowercased().trimmingCharacters(in: .whitespaces)
        if h.range(of: "^[a-z0-9_]{2,24}$", options: .regularExpression) == nil {
            said = "two to twenty-four, lowercase, no spaces"; return
        }
        saving = true; said = ""
        Task {
            let p = await model.saveProfile(handle: h, bio: bio)
            saving = false
            said = p ?? "Saved"
        }
    }

    private func close() {
        closeSaid = "Closing it"
        Task { if let p = await model.closeAccount() { closeSaid = p } }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(K.section).foregroundStyle(K.text)
            c()
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(K.caption).foregroundStyle(K.secondary)
            c().keynoteField()
        }
    }
}

// MARK: someone else

struct PersonPage: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var page: ProfilePage?
    @State private var failed = false
    @State private var blocking = false
    @State private var reporting = false

    var body: some View {
        ScrollView {
            if let page, let s = model.snapshot {
                content(page, s)
            } else if failed {
                ShelfEmpty(title: "Couldn't load them", text: "Pull down to try again.").padding(.top, 60)
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 120)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await fetch() }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .task { await fetch() }
        .confirmationDialog("Block \(page?.profile.handle ?? "them")?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block \(page?.profile.handle ?? "them")", role: .destructive) { Task { _ = await model.block(id) } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("You won't see anything they write, and they won't see anything you write. If either of you follows the other, that stops. You can undo this in settings.")
        }
        .sheet(isPresented: $reporting) { ReportSheet(id: id, who: page?.profile.handle ?? "them") }
    }

    private func fetch() async {
        do { page = try await model.service.profilePage(id: id); failed = false } catch { failed = page == nil }
    }

    private func content(_ p: ProfilePage, _ s: Snapshot) -> some View {
        let match = RoomsKit.People.match(mine: s.mine, theirs: p.entries)
        return VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 6) {
                CharacterView(p.profile, size: FaceSize.big, poke: true)
                Text(p.profile.handle).font(K.title).foregroundStyle(K.text).padding(.top, 8)
                Text("\(RoomsKit.People.desk(p.entries)) · \(p.entries.count) \(p.entries.count == 1 ? "review" : "reviews")")
                    .font(K.sub).foregroundStyle(K.secondary)
                if let bio = p.profile.bio, !bio.isEmpty {
                    Text(bio).font(K.body).foregroundStyle(K.text).multilineTextAlignment(.center).padding(.top, 2)
                }
                if let match {
                    Text("\(match)% match").font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(K.likely)).padding(.top, 4)
                }
                tally(p)
                if p.profile.id != s.me.id { follow(p) }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, K.gutter)
            if let r = RoomsKit.People.rates(p.entries) { RatesCard(rates: r, who: p.profile.handle) }
            meet(p, s)
            four(p)
            theirLists(p, s)
            reviews(p)
            if p.profile.id != s.me.id {
                HStack(spacing: 6) {
                    Button("Report \(p.profile.handle)") { reporting = true }
                    Text("·").foregroundStyle(K.tertiary)
                    Button("Block \(p.profile.handle)") { blocking = true }
                }
                .buttonStyle(.quiet).frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 54).padding(.bottom, 40)
    }

    private func tally(_ p: ProfilePage) -> some View {
        HStack(spacing: 14) {
            ForEach(RoomsKit.People.tally(p.entries), id: \.self) { t in
                HStack(spacing: 4) {
                    Text("\(t.count)").font(.system(size: 15, weight: .bold)).foregroundStyle(K.text)
                    Text((t.count == 1 ? (t.kind == .tv ? "show" : t.kind.label) : t.kind.plural).lowercased()).font(K.sub).foregroundStyle(K.secondary)
                }
            }
        }
        .padding(.top, 6)
    }

    private func follow(_ p: ProfilePage) -> some View {
        let on = model.following(p.profile.id)
        return Group {
            if on {
                Button("Following") { Task { await model.setFollow(p.profile.id, on: false) } }.buttonStyle(GreyPillButtonStyle(wide: false))
            } else {
                Button("Follow") { Task { await model.setFollow(p.profile.id, on: true) } }.buttonStyle(PillButtonStyle(wide: false))
            }
        }
        .padding(.top, 10)
    }

    @ViewBuilder private func meet(_ p: ProfilePage, _ s: Snapshot) -> some View {
        let rows = p.profile.id == s.me.id ? [] : RoomsKit.People.meet(mine: s.mine, theirs: p.entries)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHead("You and \(p.profile.handle)")
                VStack(spacing: 0) {
                    ForEach(rows) { m in
                        let w = model.work(m.workId) ?? p.entries.first { $0.workId == m.workId }?.work
                        if let w {
                            NavigationLink(value: w) {
                                HStack(spacing: 12) {
                                    Poster(work: w, width: 36, radius: 5)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.label).font(K.caption).foregroundStyle(K.secondary)
                                        Text(w.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(meetScores(m, who: p.profile.handle)).font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.trailing)
                                }
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .card(padding: 14)
                .padding(.horizontal, K.gutter)
            }
        }
    }

    private func meetScores(_ m: RoomsKit.People.Meet, who: String) -> String {
        guard let mine = m.mine else { return Score.label(m.theirs) }
        return mine == m.theirs ? "both \(Score.label(mine))" : "you \(Score.label(mine))\n\(who) \(Score.label(m.theirs))"
    }

    @ViewBuilder private func four(_ p: ProfilePage) -> some View {
        let ws = p.four.prefix(4).compactMap { id in model.work(id) ?? p.entries.first { $0.workId == id }?.work }
        if !ws.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("\(p.profile.handle)'s four")
                HStack(alignment: .top, spacing: 12) {
                    ForEach(ws) { w in
                        NavigationLink(value: w) { FlexPoster(work: w) }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    }
                    ForEach(ws.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                }
                .padding(.horizontal, K.gutter)
            }
        }
    }

    private func theirLists(_ p: ProfilePage, _ s: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("\(p.profile.handle)'s runs")
            if p.lists.isEmpty {
                Text("Nothing yet.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            ForEach(p.lists) { l in
                let items = p.listItems.filter { $0.listId == l.id }
                ListRowView(list: ListCard(id: l.id, title: l.title, note: l.note, owner: l.owner, curated: false, items: items, likes: []), snap: s, push: true)
            }
        }
    }

    private func reviews(_ p: ProfilePage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHead("Reviews")
            if p.entries.isEmpty {
                Text("Nothing logged yet.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            ForEach(p.entries.prefix(20)) { e in
                NavigationLink { EntryView(entry: e) } label: { ReviewRow(entry: e) }.buttonStyle(.plain)
            }
        }
    }
}

/// a bar for each half star, their usual score picked out (pt-hist)
struct RatesCard: View {
    var rates: RoomsKit.People.Rates
    var who: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "How \(who) rates") {
                Text("\(rates.count) rated").font(K.sub).foregroundStyle(K.secondary)
            }
            VStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<10, id: \.self) { i in
                        let n = rates.bins[i]
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(i + 1 == rates.mode ? K.orange : K.raised)
                            .frame(height: n == 0 ? 3 : max(8, 80 * CGFloat(n) / CGFloat(max(1, rates.most))))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 80, alignment: .bottom)
                HStack {
                    Text("½★"); Spacer(); Text("mostly \(Score.label(rates.mode).replacingOccurrences(of: "★", with: ""))s"); Spacer(); Text("5★")
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
            }
            .card(padding: 16)
            .padding(.horizontal, K.gutter)
        }
    }
}

/// one of their reviews: cover, title, when, score, and what they said
struct ReviewRow: View {
    var entry: Entry
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Poster(work: entry.work, width: 44, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.work?.title ?? "").font(K.row).foregroundStyle(K.text).lineLimit(1)
                Text([entry.work?.kind.label, Said.day(entry.ratedOn)].compactMap { $0 }.joined(separator: " · ")).font(K.sub).foregroundStyle(K.secondary)
                if let n = entry.note, !n.isEmpty {
                    Text(n).font(.system(size: 14)).foregroundStyle(K.text.opacity(0.85)).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            ScoreText(score: entry.score, size: 15, colour: K.secondary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// "Report X": which it is, and anything else (openReport)
struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: String
    var who: String
    /// a post, or a reply on one: what the report is about besides the person
    var entry: String? = nil
    var what: String? = nil
    /// a reply's words go with the report, so whoever reads it knows which one
    var quoted: String? = nil
    @State private var why: String?
    @State private var note = ""
    @State private var sending = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Report \(what ?? who)").font(K.title).foregroundStyle(K.text)
                Text("A person reads these, within a day. Tell us which it is.").font(K.sub).foregroundStyle(K.secondary)
                Wrap(spacing: 8) {
                    ForEach(ReportReason.all) { r in Chip(text: r.label, on: why == r.id) { why = r.id; Haptics.tap() } }
                }
                Text("Anything else").font(K.caption).foregroundStyle(K.secondary).padding(.top, 6)
                TextField("", text: $note, prompt: Text("Optional — what should they know?").foregroundColor(K.tertiary), axis: .vertical)
                    .lineLimit(3...6).font(K.body).foregroundStyle(K.text).tint(K.orange)
                    .padding(14).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
                    .onChange(of: note) { _, n in if n.count > 400 { note = String(n.prefix(400)) } }
                Button(sending ? "Sending" : "Send the report") {
                    guard let why else { return }
                    sending = true
                    Task { if await model.report(id, entry: entry, reason: why, note: reportNote(quoted, note)) { dismiss() } else { sending = false } }
                }
                .buttonStyle(.pill).disabled(why == nil || sending).padding(.top, 8)
                Button("Not now") { dismiss() }.buttonStyle(.quiet).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, K.gutter).padding(.top, 28).padding(.bottom, 30)
        }
        .background(K.ground)
        .overlay { ToastView(bottom: 24) }
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
    }
}

/// a reply's words go first, so whoever reads the report knows which reply it was
func reportNote(_ quoted: String?, _ note: String) -> String {
    [quoted.map { "Reply: " + $0 }, note.isEmpty ? nil : note].compactMap { $0 }.joined(separator: "\n")
}
