import SwiftUI
import UIKit
import UserNotifications
import RoomsKit

// You (your character, counts, favourites, your lists, settings) and other people's pages,
// which read the same way. From renderYou, #ytChange, openProfile and profTaste in
// index.html. Both open in the front sheet, so a title, a list or a person pushes inside it.

/// where You goes inside its sheet
enum YouStop: Hashable { case settings, ai }

// MARK: You

struct YouPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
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
                    Button("Change your head") { model.picking = true }
                        .buttonStyle(.greyPill).padding(.horizontal, K.gutter)
                    share(s)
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
                guard model.launch.screen == .shareweek || model.launch.screen == .sharepage else { return }
                try? await Task.sleep(for: .seconds(1)); picture = model.launch.screen == .sharepage ? .page : .week
            }
            .alert("A new run", isPresented: $naming) {
                TextField("Two hours or less", text: $newTitle)
                Button("Make it") { Task { _ = await model.newList(newTitle) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("What's it of? Heist films, books for a long flight, the ones that made you cry. Anyone on Print Run can see it.")
            }
        }
    }

    /// your year, and what you can send: one card, a line each
    private func share(_ s: Snapshot) -> some View {
        VStack(spacing: 0) {
            if let y = Review.storyYear(today: Stamp.today()) {
                shareRow("Your \(y) in review", { FinShape().fill(K.orange).frame(width: 22, height: 18) }) { model.yearStoryAt = nil; model.yearStory = y }
                Hairline().padding(.leading, 50)
            }
            if ShareCards.week(s, today: Stamp.today()) != nil {
                shareRow("Share your week", { Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(K.orange) }) { picture = .week }
                Hairline().padding(.leading, 50)
            }
            shareRow("Share your page", { CharacterView(s.me, size: 24) }) { picture = .page }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
        .padding(.horizontal, K.gutter)
    }

    private func shareRow<I: View>(_ title: String, @ViewBuilder _ icon: () -> I, go: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); go() } label: {
            HStack(spacing: 12) {
                icon().frame(width: 22)
                Text(title).font(K.row).foregroundStyle(K.text)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
            }
            .padding(.horizontal, 16).frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// who you are, in your colour (youhero in index.html): your handle huge behind your
    /// character standing big, then the handle and what you say about yourself
    private func cover(_ s: Snapshot) -> some View {
        let c = Blob(s.me)
        let tone = Inks.of(c, onPaper: false).head
        return VStack(spacing: 4) {
            ZStack {
                Text(s.me.handle).font(.system(size: 140, weight: .black)).tracking(-6)
                    .foregroundStyle(tone.opacity(0.22))
                    .lineLimit(1).minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity)
                    .offset(y: -20)
                CharacterView(character: c, size: FaceSize.big, poke: true)
                    .offset(y: 20)
            }
            .frame(height: 200)
            Text(s.me.handle).font(.fit(size: 26, weight: .heavy)).foregroundStyle(K.text)
            Text(RoomsKit.People.desk(s.mine)).font(K.sub).foregroundStyle(K.secondary)
            if let bio = s.me.bio, !bio.isEmpty {
                Text(bio).font(K.body).foregroundStyle(K.text.opacity(0.8)).multilineTextAlignment(.center).padding(.top, 2)
            }
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(K.card))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold)).foregroundStyle(K.text)
                    .frame(width: 38, height: 38).background(Circle().fill(.white.opacity(0.08)))
            }
            .accessibilityLabel("Close")
            .padding(12)
        }
        .overlay(alignment: .topTrailing) {
            NavigationLink(value: YouStop.settings) {
                Image(systemName: "gearshape").font(.system(size: 17, weight: .semibold)).foregroundStyle(K.text)
                    .frame(width: 38, height: 38).background(Circle().fill(.white.opacity(0.08)))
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
                let n = t.first { $0.kind == k }?.count ?? 0
                // to the Journal, on that kind
                Button {
                    Haptics.tap()
                    model.journalAsk = k
                    UserDefaults.standard.set(LibraryTab.Shelf.journal.rawValue, forKey: "shelf")
                    model.tab = .library
                    dismiss()
                } label: {
                    VStack(spacing: 2) {
                        CountTo(n: n).font(.fit(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                        Text(k.plural).font(K.sub).foregroundStyle(K.secondary)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(n == 0)
                .accessibilityLabel("\(n) \(k.plural.lowercased())")
                .accessibilityHint("Opens them in your Journal")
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
                                Text(w.title).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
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

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.quiet)
                Spacer()
                Text("Your head").font(K.row).foregroundStyle(K.text)
                Spacer()
                Button("Done") { let b = blob; dismiss(); Task { await model.saveCharacter(b) } }
                    .font(.fit(size: 15, weight: .bold)).foregroundStyle(K.orange)
            }
            .padding(.top, 18)
            CharacterView(character: blob, size: FaceSize.big, poke: true).id("\(blob.head)-\(blob.ink)")
            Text("\(blob.headName) in \(blob.inkName.lowercased())").font(K.sub).foregroundStyle(K.secondary)
            HStack(spacing: 18) {
                ForEach(Blob.inks.indices, id: \.self) { i in
                    let on = blob.ink == i
                    Button { start = Blob.of(head: blob.head, ink: i); Haptics.tap() } label: {
                        VStack(spacing: 5) {
                            Circle().fill(Color(hexString: Blob.inkHexes[i])).frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(on ? .white : .clear, lineWidth: 2.5).padding(-5))
                            Text(Blob.inks[i]).font(.fit(size: 11, weight: .semibold)).foregroundStyle(on ? K.text : K.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Blob.inks[i])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            ScrollViewReader { reader in ScrollView {
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(Blob.heads.indices, id: \.self) { i in
                        let on = blob.head == i
                        Button { start = Blob.of(head: i, ink: blob.ink); Haptics.tap() } label: {
                            VStack(spacing: 6) {
                                CharacterView(character: Blob.of(head: i, ink: blob.ink), size: FaceSize.card)
                                    .padding(6)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? .white : .clear, lineWidth: 2.5))
                                Text(Blob.heads[i]).font(.fit(size: 12, weight: .semibold))
                                    .foregroundStyle(on ? K.text : K.secondary).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Blob.heads[i])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            // open on the one you wear, wherever it is in the grid
            .onAppear { reader.scrollTo(blob.head, anchor: .center) } }
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
    }
}

// MARK: Settings

/// The foot of Settings, as in every Thinkswim app: the studio's crest, who made it, the version.
private struct StudioFoot: View {
    var version: String
    var body: some View {
        VStack(spacing: 3) {
            Image("crest").resizable().scaledToFit().frame(width: 46).padding(.bottom, 9).accessibilityHidden(true)
            Text("Made by Thinkswim").font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text)
            Text("Brisbane · Est. 2026").font(K.sub).foregroundStyle(K.secondary)
            Text(version).font(K.sub).monospacedDigit().foregroundStyle(K.tertiary).textSelection(.enabled).padding(.top, 9)
        }
        .frame(maxWidth: .infinity).padding(.top, 20)
    }
}

/// Download everything's file, on the phone only while you choose where it goes
struct SavedFile: Identifiable {
    let id = UUID()
    let url: URL
    private static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("download", isDirectory: true) }

    init(_ data: Data) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        url = Self.folder.appendingPathComponent(Export.fileName(today: Stamp.today()))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}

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
    @State private var leaving = false
    /// the account's on its way out: once is enough
    @State private var gone = false
    @State private var denied = false
    @State private var packing = false
    @State private var packSaid = ""
    @State private var file: SavedFile?

    var body: some View {
        ScrollViewReader { reader in ScrollView {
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
                        Button(saving ? "Saving" : "Save") { save() }.buttonStyle(PillButtonStyle(wide: false)).disabled(saving || !changed)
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
                    NavigationLink { ImportView().environment(\.pushed, true) } label: {
                        Text("Import a log from another app").font(.fit(size: 17, weight: .semibold)).foregroundStyle(K.text)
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
                    Toggle(isOn: Binding(get: { push }, set: { on in Task { push = await model.setPush(on); await look() } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("When your people log something").font(K.body).foregroundStyle(K.text)
                            Text("And when someone reacts, replies or tells you to watch something").font(K.sub).foregroundStyle(K.secondary)
                        }
                    }
                    .tint(K.orange)
                    .card(padding: 14)
                    if denied {
                        Text("Your iPhone has them switched off for Print Run.").font(K.sub).foregroundStyle(K.secondary)
                        Button("Open iPhone settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } }
                            .buttonStyle(GreyPillButtonStyle(wide: false))
                    }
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
                        Link("Privacy policy", destination: URL(string: "https://thinkswim.com.au/printrun-privacy.html")!)
                        Link("Terms of use", destination: URL(string: "https://thinkswim.com.au/printrun-terms.html")!)
                        Link("Contact us", destination: URL(string: "mailto:support@thinkswim.com.au")!)
                    }
                    .font(K.body).tint(K.orange)
                    // TMDB's own logo, as they draw it: their terms ask for it beside the words
                    Image("tmdb").resizable().scaledToFit().frame(width: 108).padding(.top, 6).accessibilityLabel("TMDB")
                    Text("Film and TV information and images from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.\nWhere to watch: availability from JustWatch, via TMDB.\nGame information and covers from IGDB.com.\nBook information and covers from Open Library.")
                        .font(K.sub).foregroundStyle(K.tertiary).fixedSize(horizontal: false, vertical: true)
                }
                .id("about")
                group("Account") {
                    Button("Log out") { leaving = true }.buttonStyle(.greyPill)
                        .confirmationDialog("Log out?", isPresented: $leaving, titleVisibility: .visible) {
                            Button("Log out") { Task { await model.logOut() } }
                        } message: { Text("Your log stays where it is. This phone stops getting notifications until you're back.") }
                }
                group("Your log, to keep") {
                    Text("Everything your account holds, in one file: your logs, runs, people and the rest.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    Button { download() } label: {
                        Text(packing ? "Getting it ready" : "Download everything").font(.fit(size: 17, weight: .semibold)).foregroundStyle(K.text)
                            .frame(maxWidth: .infinity, minHeight: 50).background(Capsule().fill(K.raised))
                    }
                    .buttonStyle(.plain).disabled(packing)
                    if !packSaid.isEmpty { Text(packSaid).font(K.sub).foregroundStyle(K.orange) }
                }
                .id("download")
                group("Close your account") {
                    Text("Everything you've logged, your runs and your rooms go, and it can't be undone. Type your handle to be sure.")
                        .font(K.sub).foregroundStyle(K.secondary)
                    TextField("", text: $closing, prompt: Text(model.me?.handle ?? "").foregroundColor(K.tertiary))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keynoteField()
                    Button("Delete my account") { close() }
                        .font(.fit(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(Color(hex: 0xFF453A).opacity(canClose ? 1 : 0.3)))
                        .disabled(!canClose || gone)
                    if !closeSaid.isEmpty { Text(closeSaid).font(K.sub).foregroundStyle(K.orange) }
                }
                StudioFoot(version: Self.version).id("foot")
            }
            .padding(.horizontal, K.gutter).padding(.top, 14).padding(.bottom, 40)
        }
        .task {
            let to: String
            switch model.launch.screen { case .credits: to = "about"; case .download: to = "download"; case .crest: to = "foot"; default: return }
            try? await Task.sleep(for: .seconds(1)); reader.scrollTo(to, anchor: .center)
        } }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(PageBar(title: "Settings"))
        // the file holds your email and all you've written, so it goes once you've sent it on
        .sheet(item: $file, onDismiss: { SavedFile.clear() }) { ActivitySheet(items: [$0.url]).presentationDetents([.medium, .large]) }
        .onAppear {
            handle = model.me?.handle ?? ""
            bio = model.me?.bio ?? ""
            push = model.pushIsOn
        }
        .task { await loadBlocked() }
        .task { await look() }
        // back from the iPhone's own settings: it may be on now
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await look() } }
    }

    private static let version: String = {
        let i = Bundle.main.infoDictionary
        return "Print Run \(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }()

    private var changed: Bool {
        handle.lowercased().trimmingCharacters(in: .whitespaces) != model.me?.handle.lowercased()
            || bio.trimmingCharacters(in: .whitespacesAndNewlines) != (model.me?.bio ?? "")
    }

    /// the switch says what's true: on only if the phone allows it too
    private func look() async {
        denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        push = model.pushIsOn && !denied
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
        if let p = NameFilter.handleProblem(h) { Haptics.nope(); said = p; return }
        saving = true; said = ""
        Task {
            let p = await model.saveProfile(handle: h, bio: bio)
            saving = false
            said = p ?? "Saved"
        }
    }

    private func download() {
        packing = true
        packSaid = ""
        Task {
            defer { packing = false }
            do { file = try SavedFile(try await model.service.exportMe()) } catch { packSaid = RoomsError.plain(error) }
        }
    }

    private func close() {
        guard !gone else { return }
        gone = true
        closeSaid = "Closing it"
        Task { if let p = await model.closeAccount() { closeSaid = p; gone = false } }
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

/// a pushed page's bar: back, and what it is, on its own ground so the page scrolls under it
struct PageBar: ViewModifier {
    var title: String
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                BackButton()
                Text(title).font(K.row).foregroundStyle(K.text)
                Spacer()
            }
            .padding(.leading, 14).padding(.vertical, 8)
            .background(K.ground)
        }
    }
}

// MARK: someone else

struct PersonPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: String
    /// how many of their reviews are showing
    @State private var upTo = 20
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
                HeadsLoading().frame(maxWidth: .infinity).padding(.top, 120)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await fetch() }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .task { await fetch() }
        .confirmationDialog("Block \(page?.profile.handle ?? "them")?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block \(page?.profile.handle ?? "them")", role: .destructive) { Task { if await model.block(id) { dismiss() } } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("You won't see anything they write, and they won't see anything you write. If either of you follows the other, that stops. You can undo this in settings.")
        }
        .sheet(isPresented: $reporting) { ReportSheet(id: id, who: page?.profile.handle ?? "them") }
    }

    private func fetch() async {
        do { page = try await model.service.profilePage(id: id); failed = false } catch { failed = page == nil }
    }

    /// your two heads overlapping, more the closer your taste is
    private func matchCard(_ match: Int, _ p: ProfilePage, _ s: Snapshot) -> some View {
        let size: CGFloat = 52
        let mine = Set(s.mine.map(\.workId))
        let both = Set(p.entries.map(\.workId)).intersection(mine).count
        return HStack(spacing: 14) {
            HStack(spacing: -size * (0.15 + 0.5 * CGFloat(match) / 100)) {
                CharacterView(s.me, size: size).printed()
                CharacterView(p.profile, size: size).printed()
            }
            .compositingGroup()
            VStack(alignment: .leading, spacing: 2) {
                Text("\(match)%").font(.fit(size: 24, weight: .heavy)).monospacedDigit().foregroundStyle(K.text)
                Text("you and \(p.profile.handle) agree" + (both > 0 ? ", across \(both) you've both logged" : ""))
                    .font(K.sub).foregroundStyle(K.secondary)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
        .padding(.horizontal, K.gutter)
        .accessibilityElement(children: .combine)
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
                tally(p)
                if p.profile.id != s.me.id { follow(p) }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, K.gutter)
            if let match, p.profile.id != s.me.id { matchCard(match, p, s) }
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
                    Text("\(t.count)").font(.fit(size: 15, weight: .bold)).foregroundStyle(K.text)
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
        LazyVStack(alignment: .leading, spacing: 4) {
            SectionHead("Reviews")
            if p.entries.isEmpty {
                Text("Nothing logged yet.").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            ForEach(p.entries.prefix(upTo)) { e in
                NavigationLink { EntryView(entry: e).environment(\.pushed, true) } label: { ReviewRow(entry: e) }.buttonStyle(.plain)
            }
            if p.entries.count > upTo {
                Button("Show more · \(p.entries.count - upTo) left") { upTo += 40 }
                    .buttonStyle(.quiet).frame(maxWidth: .infinity, minHeight: 44)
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
                .font(.fit(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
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
                    Text(Feed.noteText(n)).font(.fit(size: 14)).foregroundStyle(K.text.opacity(0.85)).lineLimit(2)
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
    /// a run
    var list: String? = nil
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
                TextField("", text: $note, prompt: Text("If you like, what should they know?").foregroundColor(K.tertiary), axis: .vertical)
                    .lineLimit(3...6).font(K.body).foregroundStyle(K.text).tint(K.orange)
                    .padding(14).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
                    .onChange(of: note) { _, n in if n.count > 400 { note = String(n.prefix(400)) } }
                Button(sending ? "Sending" : "Send the report") {
                    guard let why else { return }
                    sending = true
                    Task { if await model.report(id, entry: entry, list: list, reason: why, note: reportNote(quoted, note)) { dismiss() } else { sending = false } }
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
