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

/// Apple hands the app its push address here.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var token: ((String) -> Void)?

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
        quickActions()
        liveTidy(s)
        for n in s.nows where n.userId == s.me.id && !PartID.isPart(n.workId) { liveNow(n, in: s) }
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
        guard let room = s.rooms.first else { return nil }
        let ids = Set(s.members(of: room.id))
        let es = (s.mine + s.feed).filter { ids.contains($0.userId) && !PartID.isPart($0.workId) && $0.private != true }
            .sorted { ($0.createdAt ?? $0.ratedOn) > ($1.createdAt ?? $1.ratedOn) }
        let logs: [RoomSnapshot.Log] = es.prefix(4).compactMap { e in
            guard let w = e.work ?? s.work(e.workId) else { return nil }
            let who = e.userId == s.me.id ? "You" : s.person(e.userId)?.handle ?? "Someone"
            return RoomSnapshot.Log(who: who, title: w.title, kind: w.kind.rawValue, stars: Double(e.score) / 2, cover: w.cover,
                                    face: Faces.png(s.person(e.userId)))
        }
        let today = Stamp.today()
        let next = s.myNow.flatMap { $0.work ?? s.work($0.workId) }
            ?? s.upNext.compactMap { $0.work ?? s.work($0.workId) }.first { !s.logged($0.id) && !(($0.release ?? "") > today) }
        var snap = RoomSnapshot(room: room.name, colour: room.colour ?? "#F7B3CF", tonight: next?.title, tonightCover: next?.cover,
                                logs: logs, updated: Date().timeIntervalSince1970 * 1000)
        snap.on = onTheGo.prefix(2).map { n, w in
            RoomSnapshot.On(key: w.id, title: w.title, kind: w.kind.rawValue, verb: w.kind.nowVerb, at: n.at, cover: w.cover)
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
                                               next: w.kind == .tv ? pr?.next : nil)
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
        let ticks = TickQueue.take()
        var moved = 0
        for t in ticks {
            guard let w = work(t.key) ?? snapshot?.myNow(t.key)?.work else { continue }
            await startNow(w, at: t.at); moved += 1
        }
        if moved > 0 { say(moved == 1 ? "Up to \(ticks.last?.at ?? "")" : "\(moved) shows moved on") }
        await takeShared()
        await takeQuick()
    }

    /// the newest thing shared to Rooms from another app opens to log
    private func takeShared() async {
        let account = "shared-links"
        guard let d = SharedStore.read(account: account),
              let items = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]], let it = items.last else { return }
        SharedStore.write(Data("[]".utf8), account: account)
        let answer = SharedLink.read(url: it["url"] as? String ?? "", text: it["text"] as? String ?? "", title: it["title"] as? String ?? "")
        switch answer {
        case .work(let id, let kind):
            say("Looking it up…")
            let w = await catalog.detail(Work(id: id, kind: kind, title: ""))
            if !w.title.isEmpty { open(.title(w)) }
        case .search(let words, _):
            searchPrefill = words
            open(.search)
        case nil: break
        }
    }

    // MARK: push

    /// asks once, then saves this phone's address so the worker can reach it (apnsSave)
    func turnOnPush() async -> Bool {
        let c = UNUserNotificationCenter.current()
        let ok = (try? await c.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        guard ok else { return false }
        AppDelegate.token = { [weak self] tok in Task { @MainActor in await self?.savePush(tok) } }
        UIApplication.shared.registerForRemoteNotifications()
        return true
    }

    /// on every start: if notifications are allowed, the address is saved again
    func refreshPush() async {
        guard !service.isDemo else { return }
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
        let key = b.imageName + b.boxHex
        if let d = cache[key] { return d }
        // the badge drawn still (CharacterView's moving parts don't render off screen)
        let size: CGFloat = 28, w = size * 0.882, pad = w * CharacterImages.edgePad
        guard let img = CharacterImages.edged(b.imageName) else { return nil }
        let art = ZStack(alignment: .topLeading) {
            Circle().fill(Color(hexString: b.boxHex)).frame(width: size, height: size)
            Image(uiImage: img).resizable().interpolation(.high)
                .frame(width: w + pad * 2, height: w + pad * 2)
                .offset(x: size * 0.059 - pad, y: size * 0.1 - pad)
                .frame(width: size, height: size, alignment: .topLeading)
                .mask(alignment: .topLeading) { BadgeCut().frame(width: size, height: size) }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        let r = ImageRenderer(content: art)
        r.scale = 3
        r.isOpaque = false
        guard let d = r.uiImage?.pngData() else { return nil }
        cache[key] = d
        return d
    }
}
