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
}

@MainActor @Observable final class Outbox {
    private static let key = "outbox"
    private(set) var waiting: [PendingLog]
    /// the demo's are never kept, so CI's shots don't leak into each other
    @ObservationIgnored private let keep: Bool
    /// is there a way out to the internet right now (NWPathMonitor's answer)
    private(set) var online = true
    @ObservationIgnored private let monitor = NWPathMonitor()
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
        guard let i = waiting.lastIndex(where: { $0.work.id == id }) else { return false }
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
                                           NSURLErrorInternationalRoamingOff, NSURLErrorDNSLookupFailed]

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
        var sent = 0
        for p in outbox.waiting where p.userId == nil || p.userId == me.id {
            do {
                let saved = try await service.ensureWork(p.work, parents: p.parents)
                var d = p.draft; d.workId = saved.id
                _ = try await service.save(d, userId: me.id, editId: nil)
                // it was taken out of these on the phone when it was kept, so the snapshot
                // can't say; taking out what isn't there does no harm
                if let list = snapshot?.upNextListId { _ = try? await service.setUpNext(saved.id, on: false, userId: me.id, listId: list) }
                try? await service.stopNow(saved.id, userId: me.id)
                outbox.drop(p.id); sent += 1
                tellRooms(p.work, score: p.draft.score, note: p.draft.note, day: p.draft.ratedOn, justMe: p.draft.isPrivate == true)
            } catch {
                if outbox.isOffline(error) { break }
                // the server said no for good, or has fallen over six times: let it go. A
                // hiccup on the server's side keeps it for the next go.
                if RoomsError.refused(error) || outbox.failed(p.id) {
                    outbox.drop(p.id)
                    Haptics.nope()
                    say("Couldn't send your log of \(p.work.title)")
                } else { break }
            }
        }
        if sent > 0 {
            await load()
            say(sent == 1 ? "Sent your log" : "Sent \(sent) logs")
        }
    }
}

/// the small orange note over the tab bar while logs are waiting to go
struct WaitingNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let n = model.outbox.waiting.count
        if n > 0 {
            Label(n == 1 ? "1 log waiting to send" : "\(n) logs waiting to send", systemImage: "icloud.slash")
                .font(.fit(size: 12.5, weight: .bold)).foregroundStyle(K.onOrange)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(K.orange))
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityLabel("\(n) waiting to send when you're back online")
        }
    }
}
