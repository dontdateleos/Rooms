import Foundation
import RoomsKit

/// Features that are built and switched off. Off, never deleted, until the owner says otherwise.
enum Flags {
    /// "Wanted in here" on a room's page. On once the privacy page says Up next can be shared
    static let roomWants = false
}

extension AppModel {
    /// CI photographs it while it's off
    var roomWantsOn: Bool { Flags.roomWants || launch.screen == .roomwants || launch.screen == .roomwantsask }

    /// why this post waits until you get there, or nil when it's fine to show
    func held(_ e: Entry) -> Ahead.Held? {
        guard !shownAhead.contains(e.id), let s = snapshot else { return nil }
        return Ahead.held(e, s)
    }

    func showAnyway(_ e: Entry) {
        shownAhead.insert(e.id)
        // the newest few hundred: an old one coming back hidden is a tap
        let kept = ((UserDefaults.standard.stringArray(forKey: "shownAhead") ?? []) + [e.id]).suffix(400)
        UserDefaults.standard.set(Array(kept), forKey: "shownAhead")
    }
}
