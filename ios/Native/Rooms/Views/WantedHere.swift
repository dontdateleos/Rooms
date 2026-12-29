import SwiftUI
import RoomsKit

/// "Wanted in here", on a room's page: what two or more of you have on Up next, and a reel of
/// them for the night. Up next is private, so nothing's here until you share yours with the room,
/// and it only counts the people who have. The privacy page says how it works, so change both together.
struct WantedHere: View {
    @Environment(AppModel.self) private var model
    var room: Room
    var snap: Snapshot
    @State private var got: RoomWants?
    /// which of your services has each one
    @State private var on: [String: String] = [:]
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let got {
                SectionHead(title: "Wanted in here") {
                    if got.on && !got.wants.isEmpty { Text("on 2 or more lists").font(K.sub).foregroundStyle(K.secondary) }
                }
                .padding(.bottom, 6)
                if got.on { wanted(got) } else { offer(got) }
            }
        }
        .task(id: room.id) { await look() }
    }

    @ViewBuilder private func wanted(_ got: RoomWants) -> some View {
        if got.wants.isEmpty {
            Text(got.sharers.count < 2 ? "You're the first to share yours. Titles show up here once someone else does." : "Nothing's on two lists yet. A title counts from the day after you add it.")
                .font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
        }
        ForEach(got.wants.prefix(5)) { w in
            if let work = w.work ?? snap.work(w.workId) {
                NavigationLink(value: work) {
                    HStack(spacing: 12) {
                        Poster(work: work, width: 44, radius: 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                            HStack(spacing: 6) {
                                FaceStack(people: w.who.prefix(3).map { snap.person($0) })
                                Text(got.names(w, snap)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        if let s = on[w.workId] { Text("On \(s)").font(K.sub).foregroundStyle(K.secondary).lineLimit(1) }
                    }
                    .padding(.horizontal, K.gutter).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        if !on.isEmpty { JustWatchCredit().padding(.top, 2) }
        VStack(spacing: 6) {
            if got.reel(snap, today: Stamp.today()).count > 1 {
                NavigationLink {
                    SpinView(only: got).environment(\.pushed, true)
                        .overlay(alignment: .topTrailing) { BackButton().padding(.trailing, 14).padding(.top, 6) }
                } label: { Text("Spin these") }
                    .buttonStyle(.greyPill)
            }
            Button("Stop sharing your Up next") { share(false) }.buttonStyle(.quiet).frame(minHeight: 40).disabled(busy)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, K.gutter).padding(.top, 8)
    }

    /// what sharing does, before you say yes to it
    private func offer(_ got: RoomWants) -> some View {
        let others = got.sharers.filter { $0 != snap.me.id }.map { snap.person($0)?.handle ?? "someone" }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(others.isEmpty ? "See what you all want to watch" : "\(Feed.list(others, max: 3)) \(others.count == 1 ? "shares theirs" : "share theirs")")
                    .font(K.row).foregroundStyle(K.text)
                Text("Share your Up next with \(room.name) and titles on two or more lists show up here, from the day after they're added. Nobody sees the rest of yours.")
                    .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Share my Up next") { share(true) }.buttonStyle(GreyPillButtonStyle(wide: false)).disabled(busy)
        }
        .card()
        .padding(.horizontal, K.gutter)
    }

    private func share(_ yes: Bool) {
        busy = true
        Haptics.tap()
        Task {
            do {
                try await model.service.setShareNext(room.id, on: yes)
                // done, whatever comes of asking what's wanted: the button says so now
                withAnimation(.easeOut(duration: 0.2)) {
                    got?.on = yes
                    if !yes { got?.wants = []; got?.sharers.removeAll { $0 == snap.me.id } }
                    else if got?.sharers.contains(snap.me.id) == false { got?.sharers.append(snap.me.id) }
                }
            } catch { model.oops(error, "Couldn't change that") }
            busy = false
            await look()
        }
    }

    private func look() async {
        if model.launch.screen == .roomwants { try? await model.service.setShareNext(room.id, on: true) }
        guard let g = try? await model.service.roomWants(room.id) else { return }
        withAnimation(.easeOut(duration: 0.2)) { got = g }
        var found: [String: String] = [:]
        for w in g.wants.prefix(5) {
            guard let work = w.work ?? snap.work(w.workId), work.kind == .film || work.kind == .tv, !Task.isCancelled,
                  let o = await model.catalog.watch(work, region: Locale.current.region?.identifier ?? "AU") else { continue }
            if let n = o.included.map(\.name).first(where: { n in Services.keys([n]).contains { model.services.mine.contains($0) } }) { found[w.workId] = n }
        }
        on = found
    }
}
