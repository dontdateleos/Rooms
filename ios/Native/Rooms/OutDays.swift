import Foundation
import UserNotifications
import RoomsKit

/// whether the phone will let us say something's out
enum CanTell { case unknown, yes, unasked, no }

/// "The Bride! is out today", at nine on the morning it is, for what's on your Up next. The phone
/// holds these itself, so nothing's sent anywhere. New episodes are the worker's (worker.js).
extension AppModel {
    private static let mark = "out-"

    func keepOutDays() async {
        let c = UNUserNotificationCenter.current()
        let status = await c.notificationSettings().authorizationStatus
        let stopped = UserDefaults.standard.bool(forKey: "pushStopped")
        canTell = stopped ? .no : status == .authorized ? .yes : status == .notDetermined ? .unasked : .no
        guard !service.isDemo, let s = snapshot else { return }
        // a date that's moved since you saved it: what's coming out has the new one
        let newer = Dictionary(soon.map { ($0.id, $0.date) }, uniquingKeysWith: { a, _ in a })
        let want = canTell == .yes ? OutDay.coming(s, today: Stamp.today(), dates: newer) : []
        let waiting = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.mark) }
        let ids = Set(want.map(Self.id))
        let gone = waiting.filter { !ids.contains($0) }
        if !gone.isEmpty { c.removePendingNotificationRequests(withIdentifiers: gone) }
        for i in want where !waiting.contains(Self.id(i)) {
            let bits = i.day.split(separator: "-").compactMap { Int($0) }
            guard bits.count == 3 else { continue }
            let n = UNMutableNotificationContent()
            n.title = "\(i.title) is out today"
            n.body = "It's on your Up next."
            n.sound = .default
            n.userInfo = ["url": "#work=" + i.workId]
            let when = DateComponents(year: bits[0], month: bits[1], day: bits[2], hour: 9)
            try? await c.add(UNNotificationRequest(identifier: Self.id(i), content: n, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    /// the day's in it, so a new date is a new one and the old one goes
    private static func id(_ i: OutDay.Item) -> String { mark + i.day + "-" + i.workId }

    /// notifications off, or signed out
    func dropOutDays() {
        let c = UNUserNotificationCenter.current()
        c.getPendingNotificationRequests { rs in
            c.removePendingNotificationRequests(withIdentifiers: rs.map(\.identifier).filter { $0.hasPrefix("out-") })
        }
    }
}
