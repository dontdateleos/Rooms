import SwiftUI
import UserNotifications
import RoomsKit

/// someone's page, pushed inside the front sheet
struct PersonRef: Hashable { var id: String }

// You, Settings and other people's pages: what they ask the service for (the settings sheet,
// setFollow, blockThem, unblockThem, sendReport and delete_me in index.html).

extension AppModel {
    /// handle, bio and character, saved together; gives the problem if it didn't
    func saveProfile(handle: String, bio: String, avatar: Avatar? = nil) async -> String? {
        guard let me else { return "Not signed in" }
        do {
            let saved = try await service.updateProfile(userId: me.id, handle: handle, bio: bio, avatar: avatar ?? me.avatar)
            if var s = snapshot { s.me = saved; snapshot = s }
            Haptics.done()
            await load(saved)
            return nil
        } catch {
            Haptics.nope()
            let m = RoomsError.plain(error)
            return m.isEmpty ? "Couldn't save that" : m
        }
    }

    /// a new character, kept the moment Done is tapped
    func saveCharacter(_ b: Blob) async {
        guard let me else { return }
        let a = Avatar(blob: "\(b.colourway)-\(b.getup)", tbg: b.box, auto: false)
        if let p = await saveProfile(handle: me.handle, bio: me.bio ?? "", avatar: a) { say(p) } else { say("Looking good") }
    }

    func following(_ id: String) -> Bool { snapshot.map { RoomsKit.People.following($0, id) } ?? false }

    func setFollow(_ id: String, on: Bool) async {
        guard let me else { return }
        Haptics.tap()
        if var s = snapshot {
            s.follows.removeAll { $0.follower == me.id && $0.followee == id }
            if on { s.follows.append(Follow(follower: me.id, followee: id)) }
            snapshot = s
        }
        do { try await service.setFollow(id, on: on, userId: me.id) }
        catch { Haptics.nope(); say(on ? "Couldn't follow them" : "Couldn't unfollow") }
        await load()
    }

    func block(_ id: String) async -> Bool {
        guard let me else { return false }
        do {
            try await service.block(id, userId: me.id)
            say("Blocked \(name(id) ?? "them")")
            await load()
            return true
        } catch { Haptics.nope(); say("Couldn't block them"); return false }
    }

    func unblock(_ id: String) async {
        guard let me else { return }
        do { try await service.unblock(id, userId: me.id); await load() }
        catch { Haptics.nope(); say("Couldn't unblock them") }
    }

    func report(_ id: String, reason: String, note: String) async -> Bool {
        guard let me else { return false }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await service.report(user: id, reason: reason, note: n.isEmpty ? nil : n, userId: me.id)
            say("Reported — somebody will look at it")
            return true
        } catch { Haptics.nope(); say(RoomsError.plain(error)); return false }
    }

    // MARK: notifications

    var pushIsOn: Bool { UserDefaults.standard.string(forKey: "apnsToken") != nil }

    /// the switch in settings
    func setPush(_ on: Bool) async -> Bool {
        if on {
            guard await turnOnPush() else { say("Your phone didn't allow it"); return false }
            say("Notifications on")
            return true
        }
        await pushOff()
        say("Notifications off")
        return false
    }

    /// this phone stops getting them (pushOff)
    func pushOff() async {
        if let t = UserDefaults.standard.string(forKey: "apnsToken") { try? await service.dropPush(token: t) }
        UserDefaults.standard.removeObject(forKey: "apnsToken")
        AppDelegate.token = nil
        UIApplication.shared.unregisterForRemoteNotifications()
    }

    /// "Log out": the phone stops getting notifications first
    func logOut() async {
        await pushOff()
        await signOut()
    }

    /// the one thing that can't be undone
    func closeAccount() async -> String? {
        do {
            try await service.deleteMe()
            await pushOff()
            UserDefaults.standard.removeObject(forKey: "staleSnooze")
            await signOut()
            return nil
        } catch {
            return RoomsError.plain(error)
        }
    }
}
