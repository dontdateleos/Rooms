import SwiftUI
import RoomsKit

/// What the front sheet opens on: search, or straight onto a title.
enum Front: Identifiable, Equatable {
    case search
    case title(Work)
    var id: String {
        switch self { case .search: "search"; case .title(let w): "title:" + w.id }
    }
}

/// What the log sheet is logging: a work, and your entry on it when you're changing one.
struct LogTarget: Identifiable, Equatable {
    var work: Work
    var edit: Entry? = nil
    /// a season or episode's show (and season), saved before it
    var parents: [Work] = []
    var id: String { work.id + (edit?.id ?? "") }
}

/// a line along the bottom that says something happened, sometimes with Undo
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var undo: (@MainActor () async -> Void)?
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

// MARK: logging: everything a title page or the log sheet asks for

extension AppModel {
    var catalog: Catalog { service.catalog }

    func open(_ front: Front) { Haptics.tap(); self.front = front }

    func say(_ text: String, undo: (@MainActor () async -> Void)? = nil) {
        let t = Toast(text: text, undo: undo)
        withAnimation(.spring(duration: 0.35)) { toast = t }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(undo == nil ? 2.4 : 6))
            if toast?.id == t.id { withAnimation(.easeOut(duration: 0.25)) { toast = nil } }
        }
    }

    private func oops(_ e: Error, _ what: String) {
        Haptics.nope()
        let m = RoomsError.plain(e)
        say(m.isEmpty ? what : m)
    }

    /// change the snapshot now, then fetch the truth behind it
    private func optimistic(_ f: (inout Snapshot) -> Void) {
        guard var s = snapshot else { return }
        f(&s); snapshot = s
    }

    // MARK: Up next

    func setUpNext(_ w: Work, on: Bool, quiet: Bool = false) async {
        guard let me else { return }
        Haptics.tap()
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
        } catch { oops(error, on ? "Couldn't add that to Up next" : "Couldn't take that out") }
        await load()
    }

    // MARK: Watching

    func startNow(_ w: Work, at: String? = nil) async {
        guard let me else { return }
        let started = snapshot?.myNow(w.id) != nil
        optimistic { s in
            let was = s.myNow(w.id)
            s.nows.removeAll { $0.userId == me.id && $0.workId == w.id }
            s.nows.insert(Now(userId: me.id, workId: w.id, startedOn: was?.startedOn ?? Stamp.today(), at: at, updatedAt: Stamp.now(), work: w), at: 0)
        }
        do {
            let saved = try await service.ensureWork(w, parents: [])
            try await service.startNow(saved.id, at: at, userId: me.id, started: started)
            if !started { Haptics.done(); say("\(w.kind.nowVerb) it") }
        } catch { oops(error, "Couldn't pick that up") }
        await load()
    }

    func stopNow(_ w: Work, quiet: Bool = false) async {
        guard let me else { return }
        optimistic { s in s.nows.removeAll { $0.userId == me.id && $0.workId == w.id } }
        do {
            try await service.stopNow(w.id, userId: me.id)
            if !quiet { say("Put down") }
        } catch { oops(error, "Couldn't put that down") }
        await load()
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
    /// the toast can take it back
    @discardableResult
    func saveLog(_ draft: EntryDraft, work: Work, parents: [Work], edit: Entry?) async throws -> Entry {
        guard let me else { throw RoomsError.message("Sign in first.") }
        let saved = try await service.ensureWork(work, parents: parents)
        var d = draft; d.workId = saved.id
        let entry = try await service.save(d, userId: me.id, editId: edit?.id)
        Haptics.done()
        if edit == nil {
            let wasUpNext = snapshot?.inUpNext(saved.id) == true
            let wasNow = snapshot?.myNow(saved.id)
            if wasUpNext { try? await service.setUpNext(saved.id, on: false, userId: me.id, listId: snapshot?.upNextListId) }
            if wasNow != nil { try? await service.stopNow(saved.id, userId: me.id) }
            await load()
            if !PartID.isPart(saved.id) { flight = saved }
            say(wasUpNext ? "Logged · out of Up next" : "Logged") { [weak self] in
                guard let self else { return }
                try? await self.service.deleteEntry(id: entry.id)
                if wasUpNext { try? await self.service.setUpNext(saved.id, on: true, userId: me.id, listId: self.snapshot?.upNextListId) }
                if let n = wasNow { try? await self.service.startNow(saved.id, at: n.at, userId: me.id, started: false) }
                await self.load()
                self.say("Taken back")
            }
        } else {
            await load()
            say("Saved")
        }
        return entry
    }

    func deleteLog(_ e: Entry) async {
        do {
            try await service.deleteEntry(id: e.id)
            Haptics.done()
            await load()
            say("Deleted")
        } catch { oops(error, "Couldn't delete that") }
    }
}

/// the toast, along the bottom
struct ToastView: View {
    @Environment(AppModel.self) private var model
    var bottom: CGFloat = 12

    var body: some View {
        VStack {
            Spacer()
            if let t = model.toast {
                HStack(spacing: 14) {
                    Text(t.text).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                    if let undo = t.undo {
                        Button("Undo") {
                            model.toast = nil
                            Task { await undo() }
                        }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(K.orange)
                    }
                }
                .padding(.horizontal, 20).frame(height: 46)
                .background(Capsule().fill(.white))
                .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
                .padding(.bottom, bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(t.id)
            }
        }
        .allowsHitTesting(model.toast?.undo != nil)
    }
}
