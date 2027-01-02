import SwiftUI
import UIKit
import UserNotifications
import WidgetKit
import ActivityKit
import RoomsKit

// The iPhone's own bits, which the Capacitor app reached through RoomsNative.swift: the Home
// Screen widget, "Watching now" on the Lock Screen and its Watched button, what's shared to
// Rooms from other apps, and push. Here they're plain calls (widgetSync, liveNow, liveTidy,
// takeLockTicks, takeNativeShare and apnsSave in index.html).

/// Apple hands the app its push address here, and a tapped notification.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var token: ((String) -> Void)?
    /// a tapped notification's link, for the app to open (held until the app is ready for it)
    static var opened: ((URL) -> Void)? { didSet { if let u = waiting, let f = opened { waiting = nil; f(u) } } }
    private static var waiting: URL?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// one arriving while you're in the app still shows
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// tapped: it opens what it's about, a title, a room or the bell
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let link = response.notification.request.content.userInfo["url"] as? String, let u = DeepLink.notified(link) else { return }
        await MainActor.run {
            if let f = AppDelegate.opened { f(u) } else { AppDelegate.waiting = u }
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: "apnsToken")
        AppDelegate.token?(hex)
    }

    /// our scene delegate gets the app icon's quick actions (QuickLog.swift)
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

extension AppModel {
    /// after every load: the widget, and the Lock Screen following what you're on
    func syncNative() {
        guard !service.isDemo, let s = snapshot else { return }
        widgetSync(s)
        PhoneSearch.update(s)
        Task { await keepOutDays() }
        quickActions()
        liveTidy(s)
        for n in s.nows where n.userId == s.me.id && !PartID.isPart(n.workId) { liveNow(n, in: s) }
        Task { await knowSeasons() }
    }

    /// how long each season is, for the steps offered outside the app: asked once a show, then
    /// what's on the Home Screen and the Lock Screen is put right
    private func knowSeasons() async {
        let shows = onTheGo.prefix(3).map(\.work).filter { $0.kind == .tv && SeasonsOf.shared.of($0).isEmpty }
        guard !shows.isEmpty else { return }
        for w in shows { await SeasonsOf.shared.fetch(w, catalog: catalog) }
        guard let s = snapshot, shows.contains(where: { !SeasonsOf.shared.of($0).isEmpty }) else { return }
        quickActions()
        widgetSync(s)
        for n in s.nows where n.userId == s.me.id && shows.contains(where: { $0.id == n.workId }) { liveNow(n, in: s) }
    }

    /// your room's newest logs and what's next, for the widget
    private func widgetSync(_ s: Snapshot) {
        guard let snap = widgetSnapshot(s) else { return }
        var cmp = snap; cmp.updated = 0
        guard let key = try? JSONEncoder().encode(cmp), key != lastWidget else { return }
        lastWidget = key
        if let d = try? JSONEncoder().encode(snap) { SharedStore.write(d) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// what the widget shows (also drawn by the widget preview screen)
    func widgetSnapshot(_ s: Snapshot) -> RoomSnapshot? {
        // with no room yet it's you and whoever you follow
        let room = s.rooms.first
        let ids = room.map { Set(s.members(of: $0.id)) } ?? Set((s.mine + s.feed).map(\.userId))
        let es = (s.mine + s.feed).filter { ids.contains($0.userId) && !PartID.isPart($0.workId) && $0.private != true && !Feed.quiet($0) && held($0) == nil }
            .sorted { ($0.createdAt ?? $0.ratedOn) > ($1.createdAt ?? $1.ratedOn) }
        let logs: [RoomSnapshot.Log] = es.prefix(4).compactMap { e in
            guard let w = e.work ?? s.work(e.workId) else { return nil }
            let who = e.userId == s.me.id ? "You" : s.person(e.userId)?.handle ?? "Someone"
            return RoomSnapshot.Log(who: who, title: w.title, kind: w.kind.rawValue, stars: Double(e.score) / 2, cover: w.cover,
                                    face: Faces.png(s.person(e.userId)), id: w.id)
        }
        let today = Stamp.today()
        let next = s.myNow.flatMap { $0.work ?? s.work($0.workId) }
            ?? s.upNext.compactMap { $0.work ?? s.work($0.workId) }.first { !s.logged($0.id) && !(($0.release ?? "") > today) }
        var snap = RoomSnapshot(room: room?.name ?? "Print Run", colour: room?.colour ?? "#F7B3CF", tonight: next?.title, tonightCover: next?.cover,
                                logs: logs, updated: Date().timeIntervalSince1970 * 1000)
        snap.on = onTheGo.prefix(2).map { n, w in
            RoomSnapshot.On(key: w.id, title: w.title, kind: w.kind.rawValue, verb: w.kind.nowVerb, at: n.at, cover: w.cover,
                            lengths: w.kind == .tv ? seasonLengths(SeasonsOf.shared.of(w)) : nil)
        }
        return snap
    }

    /// starts "Watching now" for something you're on, or moves the one showing on
    private func liveNow(_ n: Now, in s: Snapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let w = n.work ?? s.work(n.workId) else { return }
        let pr = RoomsKit.Progress.of(n.at, work: w)
        var detail = ""
        if let se = pr?.season, let ep = pr?.episode { detail = "S\(se) E\(ep)" }
        else if let p = pr?.page, let of = pr?.of { detail = "p. \(p) of \(of)" }
        else if let p = pr?.percent { detail = "\(p)%" }
        let state = NowAttributes.ContentState(detail: detail, progress: pr?.percent.map { Double($0) / 100 } ?? -1,
                                               next: w.kind == .tv ? pr?.nextUp(in: SeasonsOf.shared.of(w)) : nil)
        let started = Stamp.date(n.startedOn).map { min($0, Date()) } ?? Date()
        let attrs = NowAttributes(key: w.id, title: w.title, verb: w.kind.nowVerb, colour: K.kindHex(w.kind),
                                  started: started.timeIntervalSince1970 * 1000)
        Task {
            if let running = Activity<NowAttributes>.activities.first(where: { $0.attributes.key == w.id }) {
                if running.content.state != state { await running.update(ActivityContent(state: state, staleDate: nil)) }
                return
            }
            _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        }
    }

    /// signing out: the widget, the Lock Screen and the taps waiting there stop showing
    /// (or sending) the account that's gone
    func forgetOnPhone() {
        for a in [SharedStore.account, TickQueue.account, "shared-links"] { SharedStore.remove(account: a) }
        WidgetCenter.shared.reloadAllTimelines()
        PhoneSearch.forget()
        UIApplication.shared.shortcutItems = []
        dropOutDays()
        Task { for a in Activity<NowAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// ends "Watching now" for whatever you're no longer on
    private func liveTidy(_ s: Snapshot) {
        let keep = Set(s.nows.filter { $0.userId == s.me.id }.map(\.workId))
        Task {
            for a in Activity<NowAttributes>.activities where !keep.contains(a.attributes.key) {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// back in the app: the Lock Screen's Watched taps, and anything shared to Rooms
    func cameForward() async {
        guard phase == .ready, !service.isDemo else { return }
        await sendWaiting()
        if outbox.online { await followHeld() }
        // with no signal they stay where they are, for the next time
        let ticks = outbox.online ? TickQueue.take() : []
        var moved: [TickQueue.Tick] = []
        for (i, t) in ticks.enumerated() {
            guard let w = work(t.key) ?? snapshot?.myNow(t.key)?.work else { continue }
            if await startNow(w, at: t.at) { moved.append(t) }
            else {
                // didn't go: it and the rest are put back rather than lost
                for r in ticks[i...] { TickQueue.add(r) }
                break
            }
        }
        if !moved.isEmpty { say(moved.count == 1 ? "Up to \(moved[0].at)" : "\(moved.count) shows moved on") }
        await takeShared()
        await takeQuick()
        await takeSpoken()
        // it can have been in the background for days
        if await freshen(), everyoneIs == .done { await loadEveryone() }
        await loadPicks()
    }

    /// the newest thing shared to Rooms from another app opens to log. Only that one leaves the
    /// queue, and only once it's been read: with no signal it waits, and the rest are there next time
    private func takeShared() async {
        let account = "shared-links"
        func queue() -> [[String: Any]] {
            SharedStore.read(account: account).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [[String: Any]] } ?? []
        }
        guard logging == nil, outbox.online, let it = queue().last else { return }
        func took() {
            // read again: something else can have been shared meanwhile
            var left = queue()
            if let i = left.lastIndex(where: { NSDictionary(dictionary: $0).isEqual(to: it) }) { left.remove(at: i) }
            if let d = try? JSONSerialization.data(withJSONObject: left) { SharedStore.write(d, account: account) }
        }
        let answer = SharedLink.read(url: it["url"] as? String ?? "", text: it["text"] as? String ?? "", title: it["title"] as? String ?? "")
        switch answer {
        case .work(let id, let kind):
            say("Looking it up…")
            let w = await catalog.detail(Work(id: id, kind: kind, title: ""))
            if !w.title.isEmpty { took(); open(.title(w)) }
            else if outbox.online { took(); say("Couldn't find that one") }
        case .search(let words, _):
            took()
            searchPrefill = words
            open(.search)
        case nil: took()
        }
    }

    // MARK: push

    /// asks once, then saves this phone's address so the worker can reach it (apnsSave)
    func turnOnPush() async -> Bool {
        let c = UNUserNotificationCenter.current()
        let ok = (try? await c.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        guard ok else { return false }
        UserDefaults.standard.set(false, forKey: "pushStopped")
        AppDelegate.token = { [weak self] tok in Task { @MainActor in await self?.savePush(tok) } }
        UIApplication.shared.registerForRemoteNotifications()
        return true
    }

    /// on every start: if notifications are allowed, the address is saved again
    func refreshPush() async {
        // switched off in settings stays off, whatever the phone allows
        guard !service.isDemo, !UserDefaults.standard.bool(forKey: "pushStopped") else { return }
        let s = await UNUserNotificationCenter.current().notificationSettings()
        guard s.authorizationStatus == .authorized else { return }
        AppDelegate.token = { [weak self] tok in Task { @MainActor in await self?.savePush(tok) } }
        UIApplication.shared.registerForRemoteNotifications()
    }

    private func savePush(_ tok: String) async {
        try? await service.savePush(token: tok)
    }
}

/// people's badges drawn once as small PNGs, for the widget
@MainActor enum Faces {
    private static var cache: [String: Data] = [:]

    static func png(_ p: Profile?) -> Data? {
        guard let p else { return nil }
        let b = Blob(p)
        let key = "head\(b.head)-\(b.ink)"
        if let d = cache[key] { return d }
        let art = CharacterView(character: b, size: 28)
        let r = ImageRenderer(content: art.environment(\.colorScheme, .dark))
        r.scale = 3
        r.isOpaque = false
        guard let d = r.uiImage?.pngData() else { return nil }
        cache[key] = d
        return d
    }
}
