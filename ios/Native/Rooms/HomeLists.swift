import SwiftUI
import RoomsKit

/// a list's page, pushed from a title's "In runs"
struct ListRef: Hashable { var id: String }

/// Rooms' own lists' titles, kept on the phone once found (P.rsHits in index.html)
enum CuratedStore {
    static let key = "curatedFound"
    static func load() -> [String: Work] {
        guard let d = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Work].self, from: d)) ?? [:]
    }
    static func save(_ found: [String: Work]) {
        if let d = try? JSONEncoder().encode(found) { UserDefaults.standard.set(d, forKey: key) }
    }
}

// MARK: Home and Lists: what the two tabs and a list's page ask for

extension AppModel {
    /// a work from the snapshot, or one of Rooms' own lists' titles
    func work(_ id: String) -> Work? {
        snapshot?.work(id) ?? curatedFound.values.first { $0.id == id }
    }

    /// every list Lists can show, Rooms' own among them
    var listPool: [ListCard] {
        guard let s = snapshot else { return [] }
        return Lists.pool(s, curated: Curated.all.map { $0.card(found: curatedFound) })
    }

    func list(_ id: String) -> ListCard? {
        if let def = Curated.all.first(where: { $0.id == id }) { return def.card(found: curatedFound) }
        guard let s = snapshot, let l = s.themeLists.first(where: { $0.id == id }) else { return nil }
        return ListCard(l, in: s)
    }

    /// find Rooms' own lists' titles, four at a time; the demo's are its own works
    func findCurated() {
        let todo = Curated.all.flatMap(\.items).filter { curatedFound[$0.key] == nil }
        guard !todo.isEmpty, let s = snapshot else { return }
        if s.isDemo {
            let works = Array(s.works.values)
            for it in todo { if let w = Curated.find(it, among: works) { curatedFound[it.key] = w } }
            return
        }
        let catalog = self.catalog
        Task { @MainActor in
            var at = 0
            while at < todo.count {
                let batch = Array(todo[at..<min(at + 4, todo.count)])
                let hits = await withTaskGroup(of: (String, Work?).self) { g in
                    for it in batch { g.addTask { (it.key, await Curated.find(it, catalog: catalog)) } }
                    var out: [(String, Work?)] = []
                    for await r in g { out.append(r) }
                    return out
                }
                for (k, w) in hits { if let w { curatedFound[k] = w } }
                at += 4
                if at % 12 == 0 { CuratedStore.save(curatedFound) }
            }
            CuratedStore.save(curatedFound)
        }
    }

    // MARK: finished it?

    var staleSnoozes: [String: Date] { snoozed.mapValues { Date(timeIntervalSince1970: $0) } }

    /// drag across the stars on Home: logged, and no longer something you're on
    func askLog(_ w: Work, score: Int) async -> Bool {
        let d = EntryDraft(workId: w.id, ratedOn: Stamp.today(), score: score, context: ["quick": .bool(true)], roomOnly: false)
        do { try await saveLog(d, work: w, parents: [], edit: nil); return true }
        catch { Haptics.nope(); say(RoomsError.plain(error)); return false }
    }

    /// Home's row for what you're on, hidden for a week by its ×
    func hideNow(_ w: Work) {
        quiet(w)
        Haptics.tap()
        say("Hidden till next week")
    }
    /// off Home for a week, both ways it can turn up: the row for what you're on, and
    /// "Finished it?". Hiding one used to bring the other back
    private func quiet(_ w: Work) {
        let now = Date().timeIntervalSince1970
        nowHidden[w.id] = now
        snoozed[w.id] = now
        UserDefaults.standard.set(nowHidden, forKey: "nowHidden")
        UserDefaults.standard.set(snoozed, forKey: "staleSnooze")
    }
    func nowIsHidden(_ id: String, at: Date = Date()) -> Bool {
        guard let t = nowHidden[id] else { return false }
        return at.timeIntervalSince1970 - t < 7 * 86400
    }

    /// "Finished it?" waved off for a week
    func askLater(_ w: Work) {
        quiet(w)
        Haptics.tap()
        say("Hidden till next week")
    }

    func askStop(_ w: Work) async {
        if await stopNow(w, quiet: true) { say("Put \(w.title) down") }
    }

    /// "Watched E7": up to the next episode
    func watched(_ w: Work, next: String) async {
        if await startNow(w, at: next) { Haptics.done() }
    }

    // MARK: lists

    /// make a list; gives it back so its page can open
    func newList(_ title: String, first: Work? = nil) async -> ThemeList? {
        guard let me else { return nil }
        if let p = SupabaseService.listProblem(title) { Haptics.nope(); say(p); return nil }
        do {
            var firstId: String?
            if let first { firstId = try await service.ensureWork(first, parents: []).id }
            let l = try await service.newList(title: title, first: firstId, userId: me.id)
            Haptics.done()
            await load()
            say(first == nil ? "Made it" : "On \(l.title)")
            return l
        } catch { Haptics.nope(); say(RoomsError.plain(error)); return nil }
    }

    func addToList(_ l: ListCard, _ w: Work) async {
        guard let me else { return }
        if l.workIds.contains(w.id) { say("It's already on it"); return }
        do {
            let saved = try await service.ensureWork(w, parents: [])
            try await service.addToList(l.id, workId: saved.id, userId: me.id, position: l.items.count)
            Haptics.tap()
            await load()
            say("On \(l.title)")
        } catch { Haptics.nope(); say(RoomsError.plain(error)) }
    }

    /// the runs you can put something on: yours, and your rooms' open ones
    func runsFor(_ workId: String) -> [ListCard] {
        guard let s = snapshot else { return [] }
        let mates = Set(s.roomMembers.map(\.userId))
        return listPool.filter { !$0.curated && ($0.owner == s.me.id || ($0.open && mates.contains($0.owner))) }
    }

    // MARK: tell someone

    /// "watch this" to each of them; it waits in their bell
    func handOver(_ w: Work, to people: [String], note: String?) async -> Bool {
        guard let me, !people.isEmpty else { return false }
        if let n = note, NameFilter.willNotPost(n) { Haptics.nope(); say("That word doesn't go up here. Say it another way."); return false }
        do {
            let saved = try await service.ensureWork(w, parents: [])
            try await service.handOver(saved.id, to: people, note: note, userId: me.id)
            Haptics.done()
            let names = people.compactMap { snapshot?.person($0)?.handle }
            say(names.count == 1 ? "Sent to \(names[0])" : "Sent to \(names.count) people")
            await load()
            return true
        } catch { Haptics.nope(); say(RoomsError.plain(error)); return false }
    }

    /// yes puts it on your Up next; no just clears it, and they're never told
    func answer(_ h: Handover, yes: Bool) async {
        optimistic { s in
            if let i = s.handovers.firstIndex(where: { $0.id == h.id }) { s.handovers[i].accepted = yes; s.handovers[i].actedAt = Stamp.now() }
        }
        do { try await service.answerHandover(h.id, accepted: yes) } catch { oops(error, "Couldn't answer that"); return }
        if yes, let w = h.work ?? snapshot?.work(h.workId) { await setUpNext(w, on: true) } else { Haptics.tap(); await load() }
    }

    func removeFromList(_ l: ListCard, _ workId: String) async {
        do { try await service.removeFromList(l.id, workId: workId); await load(); say("Taken off") }
        catch { Haptics.nope(); say("Couldn't take it off") }
    }

    func likeList(_ l: ListCard, on: Bool) async {
        guard let me else { return }
        Haptics.tap()
        if var s = snapshot {
            s.themeLikes.removeAll { $0.listId == l.id && $0.userId == me.id }
            if on { s.themeLikes.append(ThemeListLike(listId: l.id, userId: me.id)) }
            snapshot = s
        }
        do { try await service.likeList(l.id, on: on, userId: me.id) }
        catch { say("Couldn't like that") }
        await load()
    }

    func saveList(_ l: ListCard, on: Bool) async {
        guard let me else { return }
        do {
            try await service.saveList(l.id, on: on, userId: me.id)
            Haptics.tap()
            await load()
            say(on ? "Saved to Yours" : "Taken out of Yours")
        } catch { Haptics.nope(); say("Couldn't save it") }
    }

    /// one of Rooms' own, made into a list of yours
    func saveCurated(_ l: ListCard) async -> ThemeList? {
        guard let me, let def = Curated.all.first(where: { $0.id == l.id }) else { return nil }
        do {
            let t = try await service.newList(title: def.title, first: nil, userId: me.id)
            for (i, id) in l.workIds.enumerated() {
                guard let w = work(id), let saved = try? await service.ensureWork(w, parents: []) else { continue }
                try? await service.addToList(t.id, workId: saved.id, userId: me.id, position: i)
            }
            Haptics.done()
            await load()
            say("Saved to your runs")
            return t
        } catch { Haptics.nope(); say("Couldn't save it"); return nil }
    }

    /// everything on a list you haven't seen, onto Up next
    func addUnseen(_ ids: [String]) async {
        guard let me else { return }
        var n = 0
        for id in ids {
            guard let w = work(id) else { continue }
            do {
                let saved = try await service.ensureWork(w, parents: [])
                let list = try await service.setUpNext(saved.id, on: true, userId: me.id, listId: snapshot?.upNextListId)
                if var s = snapshot { s.upNextListId = list; snapshot = s }
                n += 1
            } catch {}
        }
        Haptics.done()
        await load()
        say(n > 0 ? "\(n) added to Up next" : "Couldn't add those just now")
    }
}
