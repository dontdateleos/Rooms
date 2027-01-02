import Foundation
import RoomsKit

/// Features that are built and switched off. Off, never deleted, until the owner says otherwise.
enum Flags {
    /// "Wanted in here" on a room's page. The privacy page says how sharing Up next works
    static let roomWants = true
    /// The top of every tab: the fan in charcoal behind the title (the owner's pick, A, on trial).
    /// Off brings back the bright band over it
    static let quietFan = true
    /// The title printed on the bright fan, in black on its widest white stripe (the owner's pick).
    /// Off brings back the charcoal fan behind it
    static let titleOnFan = true
    /// The white and orange look everywhere, whatever the phone is set to (Paper.swift): the same
    /// layout on warm white, an orange fan, light Helvetica titles, people as small stamps. Off
    /// brings back the black one
    static let paper = true
    /// The cover lights the top of each tab, no grey boxes, bigger covers. Tried, and turned down
    /// for the grey cards on black
    static let coverLight = false
    /// Ranked in white and orange as well. Off until the owner has seen it
    static let paperRanked = false
}

extension AppModel {
    var roomWantsOn: Bool { Flags.roomWants }
    /// CI photographs Ranked in the white look too, for the owner to choose from
    var paperRanked: Bool { Flags.paperRanked || launch.screen == .rankedpaper }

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
