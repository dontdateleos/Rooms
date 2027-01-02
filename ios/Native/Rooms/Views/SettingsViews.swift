import SwiftUI
import UIKit
import UserNotifications
import RoomsKit

// Settings: one list that fits a screen (the owner's pick), each row opening its own small page.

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

/// a row that opens something, with what it's set to now
private struct SettingsRow: View {
    var title: String
    var value = ""
    var colour = K.text
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(K.body).foregroundStyle(colour).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if !value.isEmpty { Text(value).font(.fit(size: 15)).foregroundStyle(K.secondary).lineLimit(1) }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
        }
        .settingsRow()
    }
}

private extension View {
    func settingsRow() -> some View {
        padding(.horizontal, 16).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
    }
    /// what every page off Settings shares
    func settingsPage(_ title: String) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, K.gutter).padding(.top, 14).padding(.bottom, 40)
            .modifier(Scrolled())
            .modifier(PageBar(title: title))
    }
}

private struct Scrolled: ViewModifier {
    func body(content: Content) -> some View {
        ScrollView { content }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .background(K.ground).toolbar(.hidden, for: .navigationBar)
    }
}

/// rows on one card, a line between each
private struct SettingsGroup<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(K.caption).foregroundStyle(K.secondary).padding(.leading, 16) }
            VStack(spacing: 0) { content }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
        }
    }
}

struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @State private var push = false
    @State private var denied = false
    @State private var blocked = 0
    @State private var ai = ""
    @State private var leaving = false
    @State private var opening = false
    @State private var opened = false
    @State private var packing = false
    @State private var packSaid = ""
    @State private var file: SavedFile?

    var body: some View {
        ScrollViewReader { reader in ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsGroup {
                    NavigationLink(value: YouStop.name) { SettingsRow(title: "Your handle and line", value: model.me?.handle ?? "") }
                    line
                    NavigationLink(value: YouStop.services) { SettingsRow(title: "What you subscribe to", value: services) }
                    line
                    Toggle(isOn: Binding(get: { push }, set: { on in Task { push = await model.setPush(on); await look() } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Notifications").font(K.body).foregroundStyle(K.text)
                            Text(denied ? "Your iPhone has them switched off for Print Run." : "When your people do something, or something on your Up next is out")
                                .font(K.sub).foregroundStyle(K.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .tint(K.orange)
                    .settingsRow()
                    if denied {
                        line
                        Button { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } } label: { SettingsRow(title: "Open iPhone settings") }
                    }
                }
                SettingsGroup(title: "Your log") {
                    NavigationLink(value: YouStop.importer) { SettingsRow(title: "Bring your log from another app") }
                    line
                    NavigationLink(value: YouStop.ai) { SettingsRow(title: "Your AI", value: ai) }
                    if forRooms > 0 {
                        line
                        Button { opening = true } label: { SettingsRow(title: "Show older logs to everyone", value: "\(forRooms)") }
                            .disabled(opened)
                            .confirmationDialog(forRooms == 1 ? "Show 1 older log to everyone?" : "Show \(forRooms) older logs to everyone?", isPresented: $opening, titleVisibility: .visible) {
                                Button("Show them") { Task { opened = true; await model.openMyLogs(); opened = false } }
                            } message: {
                                Text("Anyone on Print Run will see the stars and what you wrote, including logs you brought in from another app. Just me logs stay with you. You can change each one back later.")
                            }
                    }
                    line
                    Button { download() } label: { SettingsRow(title: "Download everything", value: packing ? "Getting it ready" : "") }
                        .disabled(packing)
                        .accessibilityHint("Everything your account holds, in one file")
                }
                if !packSaid.isEmpty { Text(packSaid).font(K.sub).foregroundStyle(K.orangeText).padding(.leading, 16).padding(.top, -12) }
                SettingsGroup(title: "About") {
                    Link(destination: URL(string: "https://thinkswim.com.au/printrun-privacy.html")!) { SettingsRow(title: "Privacy policy") }
                    line
                    Link(destination: URL(string: "https://thinkswim.com.au/printrun-terms.html")!) { SettingsRow(title: "Terms of use") }
                    line
                    Link(destination: URL(string: "mailto:support@thinkswim.com.au")!) { SettingsRow(title: "Contact us") }
                    line
                    NavigationLink(value: YouStop.credits) { SettingsRow(title: "Where our information comes from") }
                }
                SettingsGroup {
                    if blocked > 0 {
                        NavigationLink(value: YouStop.blocked) { SettingsRow(title: "Blocked", value: "\(blocked)") }
                        line
                    }
                    Button { leaving = true } label: { Text("Sign out").font(K.body).foregroundStyle(K.text).settingsRow() }
                        .confirmationDialog("Sign out?", isPresented: $leaving, titleVisibility: .visible) {
                            Button("Sign out") { Task { await model.logOut() } }
                        } message: { Text("Your log stays where it is. This phone stops getting notifications until you're back.") }
                    line
                    NavigationLink(value: YouStop.closing) { SettingsRow(title: "Close your account", colour: K.red) }
                }
                StudioFoot(version: Self.version).id("foot")
            }
            .padding(.horizontal, K.gutter).padding(.top, 8).padding(.bottom, 40)
        }
        .task {
            guard model.launch.screen == .crest else { return }
            try? await Task.sleep(for: .seconds(1)); reader.scrollTo("foot", anchor: .center)
        } }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(PageBar(title: "Settings"))
        // the file holds your email and all you've written, so it goes once you've sent it on
        .sheet(item: $file, onDismiss: { SavedFile.clear() }) { ActivitySheet(items: [$0.url]).presentationDetents([.medium, .large]) }
        .onAppear {
            push = model.pushIsOn
            // again on the way back from the pages that change them
            Task { await count() }
        }
        .task {
            await look()
            if model.launch.screen == .openlogs { try? await Task.sleep(for: .seconds(0.6)); opening = true }
        }
        // back from the iPhone's own settings: it may be on now
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await look() } }
    }

    /// logs only your rooms can see. The demo has none, so CI's shots are given a number
    private var forRooms: Int {
        if model.service.isDemo { return 48 }
        return model.snapshot.map { Feed.forRooms($0).count } ?? 0
    }

    private var line: some View { Hairline().padding(.leading, 16) }

    /// "Netflix, Stan", or how many once they don't fit
    private var services: String {
        let names = Services.all.filter { model.services.mine.contains($0.key) }.map(\.name)
        return names.count > 2 ? "\(names.count)" : names.joined(separator: ", ")
    }

    private static let version: String = {
        let i = Bundle.main.infoDictionary
        return "Print Run \(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }()

    /// the switch says what's true: on only if the phone allows it too
    private func look() async {
        denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        push = model.pushIsOn && !denied
    }

    private func count() async {
        if let me = model.me { blocked = ((try? await model.service.blocked(userId: me.id)) ?? []).count }
        if let keys = try? await model.service.aiKeys() { ai = keys.count > 1 ? "\(keys.count) keys" : keys.first?.label ?? "" }
    }

    private func download() {
        packing = true
        packSaid = ""
        Task {
            defer { packing = false }
            do { file = try SavedFile(try await model.service.exportMe()) } catch { packSaid = RoomsError.plain(error) }
        }
    }
}

struct SettingsName: View {
    @Environment(AppModel.self) private var model
    @State private var handle = ""
    @State private var bio = ""
    @State private var said = ""
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                Text(said).font(K.sub).foregroundStyle(said == "Saved" ? K.secondary : K.orangeText)
            }
        }
        .settingsPage("Your handle and line")
        .onAppear { handle = model.me?.handle ?? ""; bio = model.me?.bio ?? "" }
    }

    private var changed: Bool {
        handle.lowercased().trimmingCharacters(in: .whitespaces) != model.me?.handle.lowercased()
            || bio.trimmingCharacters(in: .whitespacesAndNewlines) != (model.me?.bio ?? "")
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

    private func field<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(K.caption).foregroundStyle(K.secondary)
            c().keynoteField()
        }
    }
}

struct SettingsServices: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Up next shows what's on these, and tells you when something you mean to watch turns up on one.")
                .font(K.sub).foregroundStyle(K.secondary)
            Wrap(spacing: 8) {
                ForEach(Services.all, id: \.key) { s in
                    Chip(text: s.name, on: model.services.mine.contains(s.key)) { Haptics.tap(); model.services.toggle(s.key) }
                }
            }
        }
        .settingsPage("What you subscribe to")
    }
}

struct SettingsBlocked: View {
    @Environment(AppModel.self) private var model
    @State private var blocked: [Profile] = []
    @State private var loaded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if loaded && blocked.isEmpty { Text("Nobody.").font(K.body).foregroundStyle(K.secondary) }
            ForEach(blocked) { p in
                HStack(spacing: 12) {
                    CharacterView(p, size: FaceSize.row)
                    Text(p.handle).font(K.row).foregroundStyle(K.text)
                    Spacer()
                    Button("Unblock") { Task { await model.unblock(p.id); await load() } }.buttonStyle(.quiet)
                }
                .padding(.vertical, 8)
            }
        }
        .settingsPage("Blocked")
        .task { await load() }
    }
    private func load() async {
        guard let me = model.me else { return }
        blocked = (try? await model.service.blocked(userId: me.id)) ?? []
        loaded = true
    }
}

struct SettingsCredits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // TMDB's own logo, as they draw it: their terms ask for it beside the words
            Image("tmdb").resizable().scaledToFit().frame(width: 108).padding(.top, 6).accessibilityLabel("TMDB")
            Text("Film and TV information and images from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.\nWhere to watch: availability from JustWatch, via TMDB.\nGame information and covers from IGDB.com.\nBook information and covers from Open Library.")
                .font(.fit(size: 15)).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .settingsPage("Where our information comes from")
    }
}

struct SettingsClose: View {
    @Environment(AppModel.self) private var model
    @State private var closing = ""
    @State private var closeSaid = ""
    /// the account's on its way out: once is enough
    @State private var gone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Everything you've logged, your runs and your rooms go, and it can't be undone. Type your handle to be sure.")
                .font(K.body).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("", text: $closing, prompt: Text(model.me?.handle ?? "").foregroundColor(K.tertiary))
                .textInputAutocapitalization(.never).autocorrectionDisabled().keynoteField()
            Button("Delete my account") { close() }
                .font(.fit(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(K.red.opacity(canClose ? 1 : 0.3)))
                .disabled(!canClose || gone)
            if !closeSaid.isEmpty { Text(closeSaid).font(K.sub).foregroundStyle(K.orangeText) }
        }
        .settingsPage("Close your account")
    }

    private var canClose: Bool {
        !closing.isEmpty && closing.lowercased().trimmingCharacters(in: .whitespaces) == model.me?.handle.lowercased()
    }

    private func close() {
        guard !gone else { return }
        gone = true
        closeSaid = "Closing it"
        Task { if let p = await model.closeAccount() { closeSaid = p; gone = false } }
    }
}
