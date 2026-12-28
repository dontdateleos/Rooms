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
        let a = Avatar(blob: "\(b.colourway)-\(b.getup)", tbg: b.inkTbg, auto: false)
        if let p = await saveProfile(handle: me.handle, bio: me.bio ?? "", avatar: a) { say(p) } else { say("Looking good") }
    }

    func following(_ id: String) -> Bool { snapshot.map { RoomsKit.People.following($0, id) } ?? false }

    func setFollow(_ id: String, on: Bool) async {
        guard let me else { return }
        Haptics.tap()
        let before = snapshot?.follows
        if var s = snapshot {
            s.follows.removeAll { $0.follower == me.id && $0.followee == id }
            if on { s.follows.append(Follow(follower: me.id, followee: id)) }
            snapshot = s
        }
        do { try await service.setFollow(id, on: on, userId: me.id) }
        catch { if let before { snapshot?.follows = before }; Haptics.nope(); say(on ? "Couldn't follow them" : "Couldn't unfollow") }
        await load()
    }

    func block(_ id: String) async -> Bool {
        guard let me else { return false }
        do {
            try await service.block(id, userId: me.id)
            // gone from what's already on the phone too, not just the next fetch
            everyone.removeAll { $0.userId == id }
            for k in older.keys { older[k]?.removeAll { $0.userId == id } }
            for k in monthLogs.keys { monthLogs[k]?.removeAll { $0.userId == id } }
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

    func report(_ id: String, entry: String? = nil, list: String? = nil, reason: String, note: String) async -> Bool {
        guard let me else { return false }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await service.report(user: id, entry: entry, list: list, reason: reason, note: n.isEmpty ? nil : n, userId: me.id)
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
            await keepOutDays()
            return true
        }
        await pushOff()
        UserDefaults.standard.set(true, forKey: "pushStopped")
        await keepOutDays()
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

    /// "Sign out": the phone stops getting notifications first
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

// MARK: rooms (create_room, join_room, leave_room, inviteLink in index.html)

extension AppModel {
    /// you can be in three
    static let roomLimit = 3

    /// opens it and shows its feed; gives the problem if it didn't
    func createRoom(_ name: String) async -> String? {
        guard (snapshot?.rooms.count ?? 0) < Self.roomLimit else { return "Leave a room to open another. You can be in up to three rooms." }
        do {
            let r = try await service.createRoom(name: name)
            UserDefaults.standard.set(r.id, forKey: "feedRoom")
            await load()
            Haptics.done(); say("\(r.name) is open")
            return nil
        } catch { Haptics.nope(); return RoomsError.plain(error) }
    }

    func joinRoom(_ code: String) async -> String? {
        let c = code.trimmingCharacters(in: .whitespaces)
        let rooms = snapshot?.rooms ?? []
        if rooms.count >= Self.roomLimit && !rooms.contains(where: { ($0.code ?? "").lowercased() == c.lowercased() }) {
            return "Leave a room to join another. You can be in up to three rooms."
        }
        do {
            let r = try await service.joinRoom(code: c)
            UserDefaults.standard.set(r.id, forKey: "feedRoom")
            await load()
            if !rooms.contains(where: { $0.id == r.id }), let me {
                let n = Ping.joined(snapshot?.rooms.first { $0.id == r.id } ?? r, by: me.handle)
                Task { await service.tell(n) }
            }
            Haptics.done(); say("You're in \(snapshot?.rooms.first { $0.id == r.id }?.name ?? r.name)")
            return nil
        } catch { Haptics.nope(); let m = RoomsError.plain(error); return m.isEmpty ? "That code didn't work" : m }
    }

    /// only whoever opened it; old links stop working (room_new_code)
    func newRoomCode(_ r: Room) async {
        do {
            _ = try await service.newRoomCode(r.id)
            await load()
            Haptics.done(); say("New code for \(r.name)")
        } catch { Haptics.nope(); say(RoomsError.plain(error)) }
    }

    /// only whoever opened it. Nil once it's renamed, else what was wrong (rename_room)
    func renameRoom(_ r: Room, to name: String) async -> String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n == r.name { return nil }
        do {
            let now = try await service.renameRoom(r.id, name: n)
            if let i = snapshot?.rooms.firstIndex(where: { $0.id == r.id }) { snapshot?.rooms[i].name = now.name }
            Haptics.done(); say("It's \(now.name) now")
            return nil
        } catch { Haptics.nope(); return RoomsError.plain(error) }
    }

    /// only whoever opened it; they're out, and the code won't let them back (room_remove_member)
    func removeFromRoom(_ r: Room, _ id: String) async {
        let name = snapshot?.person(id)?.handle ?? "They"
        do {
            try await service.removeMember(r.id, userId: id)
            await load()
            Haptics.done(); say("\(name) is out of \(r.name)")
        } catch { Haptics.nope(); say(RoomsError.plain(error)) }
    }

    /// anyone in it; shows straight away, and goes back if it didn't save (set_room_symbol)
    func setRoomSymbol(_ r: Room, _ symbol: String) async {
        guard let i = snapshot?.rooms.firstIndex(where: { $0.id == r.id }) else { return }
        let was = snapshot?.rooms[i].symbol
        snapshot?.rooms[i].symbol = symbol
        Haptics.tap()
        do { try await service.setRoomSymbol(r.id, symbol: symbol) }
        catch {
            if let j = snapshot?.rooms.firstIndex(where: { $0.id == r.id }) { snapshot?.rooms[j].symbol = was }
            Haptics.nope(); say(RoomsError.plain(error))
        }
    }

    /// true once you're out
    func leaveRoom(_ r: Room) async -> Bool {
        do {
            try await service.leaveRoom(r.id)
            if UserDefaults.standard.string(forKey: "feedRoom") == r.id { UserDefaults.standard.set("", forKey: "feedRoom") }
            say("You left \(r.name)")
            await load()
            return true
        } catch { Haptics.nope(); say(RoomsError.plain(error)); return false }
    }

    /// the link that brings someone in, through the worker so a chat shows the room and who
    /// sent it (inviteLink)
    func inviteLink(_ r: Room) -> URL? {
        guard let code = r.code, let me else { return nil }
        let b = Blob(me)
        var c = URLComponents(string: "https://rooms.jordandf1.workers.dev/i/\(code)/Rooms/")
        c?.queryItems = [URLQueryItem(name: "by", value: me.handle), URLQueryItem(name: "av", value: "\(b.colourway)-\(b.getup)-\(b.box)")]
        return c?.url
    }
}
