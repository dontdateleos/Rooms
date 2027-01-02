import SwiftUI
import RoomsKit

/// What the front sheet opens on: search, or straight onto a title.
enum Front: Identifiable, Equatable {
    case search
    case title(Work)
    /// one person's log, from a face in the Feed
    case entry(Entry)
    /// a list's page, by id: one somebody made, or one of Rooms' own
    case list(String)
    /// your own page
    case you
    /// somebody else's page
    case person(String)
    /// the bell: what happened
    case notes
    /// bringing a log from Letterboxd and the rest
    case importer
    /// Tonight's reel
    case spin
    /// your best of each year things came out, and one year of it
    case byYear, year(YearRef)
    var id: String {
        switch self {
        case .search: "search"; case .title(let w): "title:" + w.id; case .entry(let e): "entry:" + e.id; case .list(let id): "list:" + id
        case .you: "you"; case .person(let id): "person:" + id; case .notes: "notes"; case .importer: "importer"; case .spin: "spin"
        case .byYear: "byyear"; case .year(let y): "year:\(y.kind.rawValue):\(y.year)"
        }
    }
    /// a title page grows out of its poster
    var zoomID: String? { if case .title(let w) = self { return w.id }; return nil }
}

/// What the log sheet is logging: a work, and your entry on it when you're changing one.
struct LogTarget: Identifiable, Equatable {
    var work: Work
    var edit: Entry? = nil
    /// a season or episode's show (and season), saved before it
    var parents: [Work] = []
    /// "Me too": a friend's log of it, whose stars and bubbles this one starts from. Nothing
    /// is logged until you say so
    var copy: Entry? = nil
    /// a log your AI sent: filled in, waiting for you to check it and log it
    var pick: AIPick? = nil
    var id: String { work.id + (edit?.id ?? "") }
}

/// a line along the bottom that says something happened, sometimes with Undo
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var undo: (@MainActor () async -> Void)?
    /// bad news: said straight after something failed
    var bad = false
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

// MARK: logging: everything a title page or the log sheet asks for

extension AppModel {
    var catalog: Catalog { service.catalog }

    func open(_ front: Front) { Haptics.tap(); self.front = front }

    /// the log sheet, over its title's page if nothing's open yet
    func openLog(_ t: LogTarget) {
        guard front == nil else { logging = t; return }
        front = .title(t.work)
        Task { @MainActor in try? await Task.sleep(for: .seconds(0.6)); logging = t }
    }

    func say(_ text: String, undo: (@MainActor () async -> Void)? = nil) {
        let t = Toast(text: text, undo: undo, bad: Date().timeIntervalSince(Haptics.lastNope) < 0.6)
        withAnimation(.spring(duration: 0.35)) { toast = t }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(undo == nil ? 2.4 : 6))
            if toast?.id == t.id { withAnimation(.easeOut(duration: 0.25)) { toast = nil } }
        }
    }

    func oops(_ e: Error, _ what: String) {
        Haptics.nope()
        let m = RoomsError.plain(e)
        say(m.isEmpty ? what : m)
    }

    /// change the snapshot now, then fetch the truth behind it
    func optimistic(_ f: (inout Snapshot) -> Void) {
        guard var s = snapshot else { return }
        f(&s); snapshot = s
    }

    // MARK: Up next

    /// true when it went in (so a caller's own words aren't said over a failure)
    @discardableResult
    func setUpNext(_ w: Work, on: Bool, quiet: Bool = false) async -> Bool {
        guard let me else { return false }
        Haptics.tap()
        let before = snapshot
        optimistic { s in
            s.upNext.removeAll { $0.workId == w.id }
            if on { s.upNext.insert(ListItem(listId: s.upNextListId ?? "", workId: w.id, addedAt: Stamp.now(), position: nil, work: w), at: 0) }
            s.works[w.id] = s.works[w.id] ?? w
        }
        do {
            let saved = try await service.ensureWork(w, parents: [])
            let list = try await service.setUpNext(saved.id, on: on, userId: me.id, listId: snapshot?.upNextListId)
            optimistic { $0.upNextListId = list }
            if !quiet { say(on ? "In Up next" : "Out of Up next") }
        } catch { snapshot = before; oops(error, on ? "Couldn't add that to Up next" : "Couldn't take that out"); await load(); return false }
        await load()
        return true
    }

    // MARK: Watching

    @discardableResult
    func startNow(_ w: Work, at: String? = nil) async -> Bool {
        guard let me else { return false }
        let started = snapshot?.myNow(w.id) != nil
        let before = snapshot
        optimistic { s in
            let was = s.myNow(w.id)
            s.nows.removeAll { $0.userId == me.id && $0.workId == w.id }
            s.nows.insert(Now(userId: me.id, workId: w.id, startedOn: was?.startedOn ?? Stamp.today(), at: at, updatedAt: Stamp.now(), work: w), at: 0)
        }
        do {
            let saved = try await service.ensureWork(w, parents: [])
            try await service.startNow(saved.id, at: at, userId: me.id, started: started)
            if !started { Haptics.done(); say("\(w.kind.nowVerb) it") }
        } catch { snapshot = before; oops(error, "Couldn't pick that up"); await load(); return false }
        await load()
        return true
    }

    @discardableResult
    func stopNow(_ w: Work, quiet: Bool = false) async -> Bool {
        guard let me else { return false }
        let before = snapshot
        optimistic { s in s.nows.removeAll { $0.userId == me.id && $0.workId == w.id } }
        do {
            try await service.stopNow(w.id, userId: me.id)
            if !quiet { say("Put down") }
        } catch { snapshot = before; oops(error, "Couldn't put that down"); await load(); return false }
        await load()
        return true
    }

    // MARK: episodes

    /// tick an episode off: it's saying where you're up to, so the show goes into what you're
    /// on at the furthest episode ticked (tickEpisode in index.html)
    func tick(_ ep: Work, season: Work?, show: Work, on: Bool) async {
        guard let me, let p = PartID(ep.id) else { return }
        Haptics.tap()
        optimistic { s in if on { s.seen.insert(ep.id) } else { s.seen.remove(ep.id) } }
        do {
            _ = try await service.ensureWork(ep, parents: [show] + (season.map { [$0] } ?? []))
            try await service.setSeen(ep.id, on: on, userId: me.id)
            if on, let e = p.episode, snapshot?.logged(show.id) != true {
                let cur = Progress.of(snapshot?.myNow(show.id)?.at, work: show)
                let further = cur?.season == nil || p.season > (cur?.season ?? 0) || (p.season == cur?.season && e > (cur?.episode ?? 0))
                if further { await startNow(show, at: "S\(p.season) E\(e)") }
            }
        } catch {
            optimistic { s in if on { s.seen.remove(ep.id) } else { s.seen.insert(ep.id) } }
            oops(error, "Couldn't tick that off")
        }
    }

    // MARK: logging

    /// save from the log sheet; after a new log it leaves Up next and what you're on, and
    /// the toast can take it back;
    /// nil when there was no signal: it's kept on the phone and goes when you're back (Outbox)
    @discardableResult
    /// `quiet`: the log sheet shows what happened itself (no toast, no flight); a new log's undo
    /// is kept for `undoQuietLog`
    func saveLog(_ given: EntryDraft, work: Work, parents: [Work], edit: Entry?, quiet: Bool = false) async throws -> Entry? {
        guard let me else { throw RoomsError.message("Sign in first.") }
        // a change to this one is waiting: it goes with that, or the older could land on top
        if let edit, outbox.change(edit.id, to: given) {
            let now = given.on(edit)
            hold(now); editEntry(edit.id) { $0 = now }
            Task { await sendWaiting() }
            return now
        }
        let id = edit == nil ? given.id ?? UUID().uuidString.lowercased() : nil
        var kept = given; kept.id = id
        let draft = kept
        let saved: Work, entry: Entry
        do {
            saved = try await service.ensureWork(work, parents: parents)
            var d = draft; d.workId = saved.id
            entry = try await service.save(d, userId: me.id, editId: edit?.id)
        } catch where !service.isDemo && outbox.isOffline(error) {
            // a change to a log that's up already: a note, new stars, "Just me". It waits as a
            // new log does, and it's shown here as changed meanwhile
            if let edit {
                outbox.add(PendingLog(draft: draft, work: work, parents: parents, userId: me.id, sentAs: edit.id, isChange: true))
                let now = draft.on(edit)
                hold(now); editEntry(edit.id) { $0 = now }
                say("Saved on your phone · it'll send when you're back online")
                return now
            }
            let nows = snapshot?.nows ?? [], next = snapshot?.upNext ?? []
            let waiting = PendingLog(draft: draft, work: work, parents: parents, userId: me.id)
            quietUndo = { [weak self] in
                guard let self else { return false }
                // it may have gone while the sheet was open: then it's taken back from there
                let there = self.outbox.find(waiting.id)?.sentAs ?? (self.outbox.find(waiting.id) == nil ? self.outbox.sent[work.id]?.id : nil)
                if let there {
                    do { try await self.service.deleteEntry(id: there) }
                    catch { self.oops(error, "Couldn't take that back"); return false }
                    if next.contains(where: { $0.workId == work.id }) {
                        try? await self.service.setUpNext(work.id, on: true, userId: me.id, listId: self.snapshot?.upNextListId)
                    }
                    if let n = nows.first(where: { $0.userId == me.id && $0.workId == work.id }) {
                        try? await self.service.startNow(work.id, at: n.at, userId: me.id, started: false)
                    }
                    self.outbox.drop(waiting.id)
                    await self.load()
                    self.say("Taken back")
                    return true
                }
                self.outbox.drop(waiting.id)
                // it can have got there with only the answer lost
                if let id { Task { try? await self.service.deleteEntry(id: id) } }
                self.optimistic { s in s.nows = nows; s.upNext = next }
                self.say("Taken back")
                return true
            }
            withAnimation {
                outbox.add(waiting)
                // out of what you're on and Up next here and now, as a sent log would be;
                // the send takes them out on the server too
                optimistic { s in
                    s.nows.removeAll { $0.userId == me.id && $0.workId == work.id }
                    s.upNext.removeAll { $0.workId == work.id }
                }
            }
            Haptics.done()
            say("Saved on your phone · it'll send when you're back online")
            return nil
        }
        Haptics.done()
        if edit == nil {
            let wasUpNext = snapshot?.inUpNext(saved.id) == true
            let wasNow = snapshot?.myNow(saved.id)
            if wasUpNext { try? await service.setUpNext(saved.id, on: false, userId: me.id, listId: snapshot?.upNextListId) }
            if wasNow != nil { try? await service.stopNow(saved.id, userId: me.id) }
            await load()
            let undo: @MainActor () async -> Bool = { [weak self] in
                guard let self else { return false }
                do { try await self.service.deleteEntry(id: entry.id) }
                catch { self.oops(error, "Couldn't take that back"); return false }
                if wasUpNext { try? await self.service.setUpNext(saved.id, on: true, userId: me.id, listId: self.snapshot?.upNextListId) }
                if let n = wasNow { try? await self.service.startNow(saved.id, at: n.at, userId: me.id, started: false) }
                await self.load()
                self.say("Taken back")
                return true
            }
            if quiet {
                quietUndo = undo
            } else {
                if !PartID.isPart(saved.id) { flight = saved }
                // Home's stars have no choice beside them, so this says who sees it
                let said = draft.roomOnly || draft.isPrivate == true ? "Logged" : "Logged for everyone"
                say(wasUpNext ? said + " · out of Up next" : said, undo: { _ = await undo() })
            }
            checkMilestone(saved, score: entry.score)
        } else if quiet {
            // a bubble or a word added in the sheet: shown here now, and everything else is
            // fetched once, as the sheet closes, not after each one
            editEntry(entry.id) { $0 = entry }
        } else {
            await load()
            say("Saved")
        }
        return entry
    }

    /// your 100th, 250th, 500th… log: once the sheets are down, the number, cut out
    func checkMilestone(_ w: Work, score: Int) {
        guard !PartID.isPart(w.id), let n = snapshot?.mine.count, Milestone.hit(n), !Milestone.seen(n) else { return }
        Milestone.mark(n)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            self.milestone = Milestone(n: n, work: w, score: score)
        }
    }

    /// takes back the log the sheet made when you let go of the stars
    func undoQuietLog() async -> Bool {
        guard let u = quietUndo else { return false }
        let ok = await u()
        if ok { quietUndo = nil }
        return ok
    }

    /// your rooms hear what you finished. Not a season or an episode, not "just me", and not
    /// something from weeks ago you're catching the diary up with
    func tellRooms(_ w: Work, score: Int, note: String?, day: String, justMe: Bool) {
        guard let s = snapshot, !justMe, !PartID.isPart(w.id),
              day >= Stamp.today(Date().addingTimeInterval(-2 * 86400)) else { return }
        // one message for all of them, so someone in two of your rooms hears it once
        let rooms = s.rooms.map(\.id).filter { s.members(of: $0).count > 1 }
        guard let first = rooms.first else { return }
        let n = Ping.logged(w, score: score, note: note, by: s.me.handle, room: first,
                            quiet: rooms.contains { Ahead.someoneIsOn(w.id, in: $0, s) }).toRooms(rooms)
        Task { await service.tell(n) }
    }

    func deleteLog(_ e: Entry) async {
        do {
            try await service.deleteEntry(id: e.id)
            outbox.dropChange(e.id)
            Haptics.done()
            await load()
            say("Deleted")
        } catch { oops(error, "Couldn't delete that") }
    }
}

// MARK: the Feed: reactions and replies

extension AppModel {
    /// change one entry wherever the snapshot holds it
    func editEntry(_ id: String, _ f: (inout Entry) -> Void) {
        if opened[id] != nil { f(&opened[id]!) }
        guard var s = snapshot else { return }
        if let i = s.feed.firstIndex(where: { $0.id == id }) { f(&s.feed[i]) }
        if let i = s.mine.firstIndex(where: { $0.id == id }) { f(&s.mine[i]) }
        if let i = s.myParts.firstIndex(where: { $0.id == id }) { f(&s.myParts[i]) }
        snapshot = s
        if let i = everyone.firstIndex(where: { $0.id == id }) { f(&everyone[i]) }
        for (k, es) in older { if let i = es.firstIndex(where: { $0.id == id }) { f(&older[k]![i]) } }
    }

    /// keep hold of one the snapshot doesn't have (from a title's page, or somebody's own), so a
    /// heart or a reply on it has somewhere to go
    func hold(_ e: Entry) { opened[e.id] = e }

    /// the entry as we hold it now, so a reaction or a reply shows at once
    func live(_ e: Entry) -> Entry {
        if let s = snapshot, let x = s.feed.first(where: { $0.id == e.id }) ?? s.mine.first(where: { $0.id == e.id })
            ?? s.myParts.first(where: { $0.id == e.id }) { return x }
        if let x = opened[e.id] { return x }
        if let x = everyone.first(where: { $0.id == e.id }) { return x }
        for es in older.values { if let x = es.first(where: { $0.id == e.id }) { return x } }
        return e
    }

    // MARK: further down a feed

    /// the next lot below what we have, for Friends (nil) or a room; false when it couldn't
    func loadOlder(_ room: String?) async -> Bool {
        let key = room ?? "", size = 60
        guard let s = snapshot, !feedEnds.contains(key), let from = Feed.bottom(s, older: older[key] ?? []) else { return true }
        do {
            let got = try await service.older(than: from, by: Array(Feed.people(s, room: room).subtracting([s.me.id])), limit: size)
            // the feed was reloaded meanwhile: these may not join on any more
            guard let now = snapshot, Feed.bottom(now, older: older[key] ?? []) == from else { return true }
            older[key, default: []] += got
            if got.count < size { feedEnds.insert(key) }
            return true
        } catch { return false }
    }

    /// the newest came in again: keep what's below them where the two still meet
    func keepOlder(under was: Snapshot?, new: Snapshot) {
        for key in Set(older.keys).union(feedEnds) {
            let room = key.isEmpty ? nil : key
            let same = was.map { Feed.people($0, room: room) == Feed.people(new, room: room) } ?? false
            let kept = same ? Feed.keep(older[key] ?? [], under: was?.feed ?? [], new: new) : []
            older[key] = kept.isEmpty ? nil : kept
            if kept.isEmpty { feedEnds.remove(key) }
        }
    }

    /// everything a room logged this month and last
    func loadMonth(_ room: String) async {
        guard let s = snapshot else { return }
        let now = Calendar.current.dateComponents([.year, .month], from: Date())
        guard let y = now.year, let m = now.month else { return }
        let since = String(format: "%04d-%02d-01", m == 1 ? y - 1 : y, m == 1 ? 12 : m - 1)
        let who = Array(Feed.people(s, room: room).subtracting([s.me.id]))
        if let es = try? await service.month(of: who, since: since) { monthLogs[room] = es }
    }

    /// the Everyone feed: the newest public posts from anyone. `Feed.everyone` cuts it to a week once it's busy
    func loadEveryone() async {
        guard let me else { return }
        if everyone.isEmpty { everyoneIs = .busy }
        do { everyone = try await service.everyone(userId: me.id); everyoneIs = .done; for e in everyone { opened[e.id] = nil } }
        catch { if everyone.isEmpty { everyoneIs = Task.isCancelled ? .idle : .failed } }
    }

    /// Popular this week, kept for twelve hours
    func loadPopular() async {
        if let at = popularAt, Date().timeIntervalSince(at) < 12 * 3600, !popular.isEmpty { return }
        let got = await catalog.popular()
        if !got.isEmpty { popular = got; popularAt = Date() }
    }

    /// the covers for someone new, once while the app's open
    func loadFamous() async {
        if famous.isEmpty { famous = await catalog.famous() }
    }

    func loadSoon() async {
        if let at = soonAt, Date().timeIntervalSince(at) < 12 * 3600, !soon.isEmpty { return }
        let got = await catalog.soon(kinds: Set(Kind.allCases))
        if !got.isEmpty { soon = got; soonAt = Date(); await keepOutDays() }
    }

    /// a title's page has asked its source: if the day it's out has moved, what's on your Up next
    /// moves with it, and so does the notification
    func learned(_ w: Work) {
        guard let r = w.release, !r.isEmpty, let s = snapshot, s.inUpNext(w.id), s.work(w.id)?.release != r else { return }
        optimistic { s in
            s.works[w.id]?.release = r
            for i in s.upNext.indices where s.upNext[i].workId == w.id { s.upNext[i].work?.release = r }
        }
        Task {
            await keepOutDays()
            _ = try? await service.ensureWork(w, parents: [])
        }
    }

    /// a heart, or a face; the same one again takes it back
    func react(_ e: Entry, kind: String) async {
        guard let me else { return }
        let cur = e.reactions?.first { $0.userId == me.id }
        let off = cur.map(ReactionKind.kind) == kind
        Haptics.tap()
        hold(e)
        editEntry(e.id) { x in
            x.reactions = (x.reactions ?? []).filter { $0.userId != me.id }
            if !off { x.reactions?.append(Reaction(entryId: e.id, userId: me.id, kind: kind == "like" ? nil : kind)) }
        }
        do {
            try await service.react(entryId: e.id, kind: off ? nil : kind, userId: me.id)
            // the first one only: changing your mind doesn't buzz them again
            if cur == nil, e.userId != me.id {
                let n = Ping.reacted(kind, to: e, title: (e.work ?? work(e.workId))?.title, by: me.handle)
                Task { await service.tell(n) }
            }
        }
        catch {
            editEntry(e.id) { x in x.reactions = e.reactions }
            Haptics.nope(); say("Couldn't react to that")
        }
    }

    /// true once it's gone
    func reply(_ e: Entry, body: String) async -> Bool {
        guard let me else { return false }
        if let p = SupabaseService.replyProblem(body) { Haptics.nope(); say(p); return false }
        do {
            var r = try await service.reply(entryId: e.id, body: body, userId: me.id)
            r.profile = r.profile ?? me
            if e.userId != me.id { let n = Ping.replied(body, to: e, by: me.handle); Task { await service.tell(n) } }
            hold(live(e))
            editEntry(e.id) { x in x.replies = (x.replies ?? []) + [r] }
            Haptics.done()
            return true
        } catch {
            Haptics.nope(); say(RoomsError.plain(error))
            return false
        }
    }

    func deleteReply(_ r: Reply, on e: Entry) async {
        hold(live(e))
        editEntry(e.id) { x in x.replies?.removeAll { $0.id == r.id } }
        do { try await service.deleteReply(id: r.id); say("Taken back") }
        catch { editEntry(e.id) { x in x.replies = e.replies }; say("Couldn't take it back") }
    }

    /// what to call somebody: you, or their handle
    func name(_ id: String) -> String? {
        if id == me?.id { return "you" }
        return snapshot?.person(id)?.handle
    }
}

/// your face on the toast: it hops for good news and shakes its head for bad (tfHop, tfShake)
private struct ToastFace: View {
    @Environment(AppModel.self) private var model
    var bad: Bool
    @State private var cue = 0
    var body: some View {
        CharacterView(model.me, size: FaceSize.row, cue: cue, cueMove: bad ? .shake : .hop, whole: true)
            .task {
                try? await Task.sleep(for: .milliseconds(420))
                cue += 1
            }
    }
}

/// the toast, along the bottom
struct ToastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var bottom: CGFloat = 12

    var body: some View {
        VStack {
            Spacer()
            if let t = model.toast {
                HStack(spacing: 10) {
                    ToastFace(bad: t.bad)
                    Text(t.text).font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.ground)
                    if let undo = t.undo {
                        Button("Undo") {
                            model.toast = nil
                            Task { await undo() }
                        }
                        .font(.fit(size: 15, weight: .bold)).foregroundStyle(K.orange)
                    }
                }
                .padding(.leading, 10).padding(.trailing, 20).frame(height: 46)
                .background(Capsule().fill(K.text))
                .shadow(color: K.shade(0.4), radius: 16, y: 6)
                .modifier(Intro(frames: Moves.squish, duration: 0.45, anchor: .bottom))
                .padding(.bottom, bottom)
                .transition(calm ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .id(t.id)
            }
        }
        .allowsHitTesting(model.toast?.undo != nil)
    }
}
