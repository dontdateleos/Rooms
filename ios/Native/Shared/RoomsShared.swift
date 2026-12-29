import Foundation
import Security
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(AppIntents)
import AppIntents
#endif

// Shared by the app and its widget extension (project.yml builds this file into both).

/// The app hands the widget a small JSON snapshot of your room. It lives in a keychain item
/// both can read: a keychain access group under the team's own prefix needs no setup in the
/// developer portal, unlike an App Group.
enum SharedStore {
    static let group = "M6AXSFYX2W.com.touringgroup.rooms.shared"
    static let service = "com.touringgroup.rooms.widget"
    static let account = "room-snapshot"

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrAccessGroup as String: group]
    }

    static func write(_ data: Data, account: String = SharedStore.account) {
        let key = base(account)
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        let status = SecItemUpdate(key as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = key
            for (k, v) in attrs { add[k] = v }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// gone, as on signing out: the widget then shows it's signed out
    static func remove(account: String = SharedStore.account) {
        SecItemDelete(base(account) as CFDictionary)
    }

    static func read(account: String = SharedStore.account) -> Data? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }
}

/// What the widget shows: the room, its newest logs, and tonight's pick.
struct RoomSnapshot: Codable {
    struct Log: Codable {
        var who: String
        var title: String
        var kind: String
        var stars: Double
        var cover: String?
        /// their badge as a PNG: the widget has no characters of its own to draw
        var face: Data? = nil
        /// the title, so a tap opens it
        var id: String? = nil
        var link: URL? { id.flatMap { URL(string: "printrun://work/" + $0) } }
    }
    /// what you're on, newest first, for the widget's one-tap step
    struct On: Codable {
        var key: String
        var title: String
        var kind: String
        var verb: String
        var at: String?
        var cover: String?
        /// how many episodes each season has, so there's no ninth of eight
        var lengths: [Int]? = nil
    }
    var room: String
    var colour: String
    var tonight: String?
    var tonightCover: String?
    var logs: [Log]
    var updated: Double
    /// today's Five Clues: the first clue (or how you did), its number and the day it's for
    var clue: String? = nil
    var clueNo: Int? = nil
    var clueDay: String? = nil
    var on: [On]? = nil
}

#if canImport(ActivityKit)
/// "Watching now" on the lock screen and in the Dynamic Island.
@available(iOS 16.1, *)
struct NowAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var detail: String      // "p. 310 of 496", "S2 E4", "40%", or ""
        var progress: Double    // 0...1, or -1 when there's nothing to measure
        var next: String? = nil // the next episode, "S1 E7", when there's a Watched button for it
    }
    var key: String             // the work's id
    var title: String
    var verb: String            // Watching, Reading, Playing
    var colour: String          // the medium's colour, as hex
    var started: Double         // ms since 1970
}
#endif

/// Taps on the lock screen's Watched button, kept until the app next opens and sends them on.
enum TickQueue {
    static let account = "lock-ticks"
    struct Tick: Codable { var key: String; var at: String }

    static func all() -> [Tick] {
        guard let d = SharedStore.read(account: account) else { return [] }
        return (try? JSONDecoder().decode([Tick].self, from: d)) ?? []
    }
    static func add(_ t: Tick) {
        var a = all().filter { $0.key != t.key }   // only the furthest one matters
        a.append(t)
        if let d = try? JSONEncoder().encode(a) { SharedStore.write(d, account: account) }
    }
    static func take() -> [Tick] {
        let a = all()
        if !a.isEmpty, let d = try? JSONEncoder().encode([Tick]()) { SharedStore.write(d, account: account) }
        return a
    }
}

/// One step on from the widget or the lock screen: kept on the phone at once (the widget
/// shows it straight away), and sent by the app, straight away if it's running, else when it
/// next opens.
enum Step {
    static let came = Notification.Name("stepTaken")

    static func take(key: String, at: String) {
        TickQueue.add(.init(key: key, at: at))
        if let d = SharedStore.read(), var s = try? JSONDecoder().decode(RoomSnapshot.self, from: d),
           let i = s.on?.firstIndex(where: { $0.key == key }) {
            s.on?[i].at = at
            if let out = try? JSONEncoder().encode(s) { SharedStore.write(out) }
        }
        WidgetCenter.shared.reloadAllTimelines()
        NotificationCenter.default.post(name: came, object: nil)
    }
}

#if canImport(ActivityKit) && canImport(AppIntents)
/// "Watched E7" (or "+10 pages") on the lock screen and the widget: says so straight away, and the app saves it when it opens.
@available(iOS 17.0, *)
struct WatchedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Move on one step"
    @Parameter(title: "Show") var key: String
    @Parameter(title: "Up to") var at: String

    init() {}
    init(key: String, at: String) { self.key = key; self.at = at }

    func perform() async throws -> some IntentResult {
        Step.take(key: key, at: at)
        for a in Activity<NowAttributes>.activities where a.attributes.key == key {
            var s = a.content.state
            s.detail = at
            s.next = nil
            await a.update(ActivityContent(state: s, staleDate: nil))
        }
        return .result()
    }
}
#endif
