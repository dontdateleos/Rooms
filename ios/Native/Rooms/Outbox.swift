import Foundation
import Network
import SwiftUI
import RoomsKit

/// Logs made with no signal: kept on the phone and sent once you're connected again, instead
/// of failing. Lives in UserDefaults, so a log waiting survives the app being closed.
struct PendingLog: Codable, Identifiable {
    var id = UUID()
    var draft: EntryDraft
    var work: Work
    var parents: [Work]
    var at = Date()
    /// whose log it is: a log waiting when you sign out never goes in under someone else
    var userId: String?
    /// sends that fell over on the server's side; let go after a few
    var tries: Int? = 0
    /// the entry it went in as, when it was changed on its way and the change hasn't gone yet
    var sentAs: String?
    /// a change to a log that was already up (`sentAs`), not a new one
    var isChange: Bool? = nil
}

@MainActor @Observable final class Outbox {
    private static let key = "outbox"
    private(set) var waiting: [PendingLog]
    /// the demo's are never kept, so CI's shots don't leak into each other
    @ObservationIgnored private let keep: Bool
    /// is there a way out to the internet right now (NWPathMonitor's answer)
    private(set) var online = true
    @ObservationIgnored private let monitor = NWPathMonitor()
    /// what the waiting logs went in as, by title, for a sheet still open on one
    private(set) var sent: [String: Entry] = [:]
    /// called when the connection comes back, to send what's waiting
    @ObservationIgnored var cameBack: (() -> Void)?

    init(keep: Bool = true) {
        self.keep = keep
        waiting = keep ? Outbox.read() : []
        monitor.pathUpdateHandler = { [weak self] p in
            Task { @MainActor in
                guard let self else { return }
                let was = self.online
                self.online = p.status == .satisfied
                if self.online && !was { self.cameBack?() }
            }
        }
        monitor.start(queue: .main)
    }

    func add(_ p: PendingLog) { waiting.append(p); save() }
    func find(_ id: UUID) -> PendingLog? { waiting.first { $0.id == id } }
    func went(_ p: PendingLog, as e: Entry) { if p.isChange != true { sent[p.work.id] = e }; drop(p.id) }
    /// what's waiting that's this person's: someone else's stays until they're back
    func waiting(for me: String?) -> [PendingLog] { waiting.filter { $0.userId == nil || $0.userId == me } }
    /// a change to a log with one already waiting: the newer takes its place, so they can't land
    /// out of order. False when there's none
    func change(_ entry: String, to draft: EntryDraft) -> Bool {
        guard let i = waiting.firstIndex(where: { $0.isChange == true && $0.sentAs == entry }) else { return false }
        waiting[i].draft = draft
        save()
        return true
    }
    func dropChange(_ entry: String) { waiting.removeAll { $0.isChange == true && $0.sentAs == entry }; save() }
    /// it's up there already: a later send changes that one, never adds another
    func mark(_ id: UUID, sentAs entry: String) {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting[i].sentAs = entry; save()
    }
    func drop(_ id: UUID) { waiting.removeAll { $0.id == id }; save() }
    /// one more failed try; true once it has had enough of them
    func failed(_ id: UUID) -> Bool {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return true }
        waiting[i].tries = (waiting[i].tries ?? 0) + 1
        save()
        return (waiting[i].tries ?? 0) >= 6
    }
    /// what you added to a log after it went into the waiting list (bubbles, a word): it waits
    /// with it and goes in the same send
    /// false when it's already gone: what you added has to be saved onto the log itself
    func update(work id: String, draft: EntryDraft) -> Bool {
        guard let i = waiting.lastIndex(where: { $0.work.id == id && $0.isChange != true }) else { return false }
        waiting[i].draft = draft
        save()
        return true
    }

    /// did this fail for want of a connection? (not for something the server said no to)
    func isOffline(_ e: Error) -> Bool {
        if !online { return true }
        var err: Error? = e
        while let x = err as NSError? {
            if x.domain == NSURLErrorDomain, Outbox.noLine.contains(x.code) { return true }
            err = x.userInfo[NSUnderlyingErrorKey] as? Error
        }
        let m = RoomsError.plain(e).lowercased()
        return m.contains("offline") || m.contains("network connection")
    }
    private static let noLine: Set<Int> = [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
                                           NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDataNotAllowed,
                                           NSURLErrorInternationalRoamingOff, NSURLErrorDNSLookupFailed,
                                           NSURLErrorSecureConnectionFailed, NSURLErrorCallIsActive]

    private func save() {
        guard keep else { return }
        if let d = try? JSONEncoder().encode(waiting) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
    private static func read() -> [PendingLog] {
        guard let d = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PendingLog].self, from: d)) ?? []
    }
}

extension AppModel {
    /// sends what's waiting, oldest first; stops at the first that can't go yet
    func sendWaiting() async {
        guard let me, !outbox.waiting.isEmpty, !sending else { return }
        sending = true
        defer { sending = false }
        var sent = 0, changes = 0
        for id in outbox.waiting(for: me.id).map(\.id) {
            guard var p = outbox.find(id) else { continue }
            do {
                let saved = try await service.ensureWork(p.work, parents: p.parents)
                var entry: Entry
                var back = false
                repeat {
                    var d = p.draft; d.workId = saved.id
                    d.id = d.id ?? id.uuidString.lowercased()
                    entry = try await service.save(d, userId: me.id, editId: p.sentAs)
                    outbox.mark(id, sentAs: entry.id)
                    // the sheet can still be open on it: a word added or "Just me" tapped while
                    // it was going goes up too, before anyone's told, and an Undo takes it back
                    guard let now = outbox.find(id) else { back = true; break }
                    if now.draft == p.draft { break }
                    p = now
                } while true
                if p.isChange == true {
                    if !back { outbox.went(p, as: entry); sent += 1; changes += 1; hold(entry) }
                    continue
                }
                if back {
                    do { try await service.deleteEntry(id: entry.id) } catch { oops(error, "Couldn't take that back") }
                    continue
                }
                outbox.went(p, as: entry)
                sent += 1
                // it was taken out of these on the phone when it was kept, so the snapshot
                // can't say; taking out what isn't there does no harm
                if let list = snapshot?.upNextListId { _ = try? await service.setUpNext(saved.id, on: false, userId: me.id, listId: list) }
                try? await service.stopNow(saved.id, userId: me.id)
                tellRooms(p.work, score: p.draft.score, note: p.draft.note, day: p.draft.ratedOn, justMe: p.draft.isPrivate == true)
            } catch {
                // taken back while it was going
                if outbox.find(id) == nil { continue }
                if outbox.isOffline(error) { break }
                // the server said no for good, or has fallen over six times: let it go. A
                // hiccup on the server's side keeps it for the next go.
                if RoomsError.refused(error) || outbox.failed(p.id) {
                    outbox.drop(p.id)
                    Haptics.nope()
                    say(p.isChange == true ? "Couldn't save your change to \(p.work.title)" : "Couldn't send your log of \(p.work.title)")
                    // back to how it really is
                    if p.isChange == true { await load() }
                } else { break }
            }
        }
        if sent > 0 {
            await load()
            say(changes == 0 ? (sent == 1 ? "Sent your log" : "Sent \(sent) logs") : sent == 1 ? "Saved your change" : "Sent \(sent) changes")
        }
    }
}

/// the small orange note at the top, level with the bell, while logs are waiting to go. It sat
/// over the tab bar, where it covered Home's main button
struct WaitingNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let mine = model.outbox.waiting(for: model.me?.id), n = mine.count
        let what = mine.contains { $0.isChange == true } ? "change" : "log"
        if n > 0 {
            Label(n == 1 ? "1 \(what) waiting to send" : "\(n) \(what)s waiting to send", systemImage: "icloud.slash")
                .font(.fit(size: 12.5, weight: .bold)).foregroundStyle(K.onOrange)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(K.orange))
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityLabel("\(n) waiting to send when you're back online")
        }
    }
}
