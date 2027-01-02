import SwiftUI
import RoomsKit

// Rooms from the Feed: "+ Room" after your rooms opens one or joins one with a code, and the
// room's faces open the room: who's in it, the code, the link, leaving (openRoom,
// openInvite and wireRoomButtons in index.html).

/// "A room": open one, or join with a code
struct NewRoomSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var asking: Ask?
    @State private var text = ""
    @State private var said = ""

    enum Ask: Identifiable { case open, join; var id: Self { self } }

    var body: some View {
        let n = model.snapshot?.rooms.count ?? 0
        VStack(spacing: 14) {
            Text("A room").font(K.title).foregroundStyle(K.text).padding(.top, 26)
            Text(n >= AppModel.roomLimit ? "You're in three, the most there can be. Leave one to open or join another."
                 : "You, a few friends and a private code. You can be in three\(n > 0 ? "; you're in \(n == 1 ? "one" : "two")" : "").")
                .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
            Button("Open a room") { text = ""; asking = .open }.buttonStyle(.pill).disabled(n >= AppModel.roomLimit).padding(.top, 6)
            Button("Join with a code") { text = ""; asking = .join }.buttonStyle(.greyPill)
            if !said.isEmpty { Text(said).font(K.sub).foregroundStyle(K.orangeText).multilineTextAlignment(.center) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).page()
        .alert("Name the room", isPresented: Binding(get: { asking == .open }, set: { if !$0 { asking = nil } })) {
            TextField("The Pit", text: $text)
            Button("Open it") { go { await model.createRoom(text) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Something your friends will recognise.") }
        .alert("Join a room", isPresented: Binding(get: { asking == .join }, set: { if !$0 { asking = nil } })) {
            TextField("PIT123", text: $text).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Join") { go { await model.joinRoom(text) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Whoever is already in it can find the code on the room.") }
    }

    private func go(_ f: @escaping () async -> String?) {
        said = ""
        Task { if let p = await f() { said = p } else { dismiss() } }
    }
}

/// the room's page: who's in it and what they're on, what they loved that you haven't got to,
/// the latest from in here, then the code, the link, sharing the year and leaving
struct RoomSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var room: Room
    @State private var leaving = false
    @State private var copied = false
    @State private var picture: ShareWhat?
    @State private var recoding = false
    @State private var picking = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var nameSaid = ""
    @State private var managing = false

    /// you opened it: its name, its code and who's in it are yours to change
    private var mine: Bool {
        (live.createdBy != nil && live.createdBy == model.snapshot?.me.id) || model.launch.screen == .roompeople
    }

    /// the room as it is now, so a new code shows straight away
    private var live: Room { model.snapshot?.rooms.first { $0.id == room.id } ?? room }

    var body: some View {
        let s = model.snapshot
        let ids = (s?.roomMembers ?? []).filter { $0.roomId == room.id }.sorted { ($0.joinedAt ?? "") < ($1.joinedAt ?? "") }.map(\.userId)
        let names = ids.map { $0 == s?.me.id ? "you" : s?.person($0)?.handle ?? "someone" }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 12) {
                    Button { Haptics.tap(); picking = true } label: {
                        Cut(name: Symbols.room(live), size: 76).foregroundStyle(K.text)
                            .frame(width: 112, height: 112)
                            .background(Circle().fill(K.card))
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(K.secondary)
                                    .frame(width: 28, height: 28).background(Circle().fill(K.raised)).offset(x: -2, y: -2)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("The room's symbol")
                    .accessibilityHint("Change it")
                    if mine {
                        Button { newName = live.name; nameSaid = ""; renaming = true } label: {
                            HStack(spacing: 8) {
                                Text(live.name).font(K.title).foregroundStyle(K.text).multilineTextAlignment(.center)
                                Image(systemName: "pencil").font(.system(size: 14, weight: .bold)).foregroundStyle(K.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Rename the room")
                    } else {
                        Text(live.name).font(K.title).foregroundStyle(K.text).multilineTextAlignment(.center)
                    }
                    if !nameSaid.isEmpty { Text(nameSaid).font(K.sub).foregroundStyle(K.orangeText).multilineTextAlignment(.center) }
                    HStack(spacing: -FaceSize.card * 0.25) {
                        ForEach(ids, id: \.self) { id in
                            if id == s?.me.id { CharacterView(s?.me, size: FaceSize.card).printed() }
                            else {
                                NavigationLink(value: PersonRef(id: id)) { CharacterView(s?.person(id), size: FaceSize.card) }
                                    .buttonStyle(.plain)
                                    .printed()
                                    .accessibilityLabel(s?.person(id)?.handle ?? "someone")
                            }
                        }
                    }
                    .compositingGroup()
                    Text(Feed.list(names, max: 6) + " · \(ids.count) \(ids.count == 1 ? "person" : "people")")
                        .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                    if mine && ids.count > 1 {
                        Button("Who's in it") { Haptics.tap(); managing = true }
                            .font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text)
                            .padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(K.raised))
                            .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity).padding(.top, 28)
                if let s {
                    onNow(s)
                    if model.roomWantsOn { WantedHere(room: live, snap: s) }
                    waiting(s)
                    lately(s)
                }
                invite.padding(.horizontal, K.gutter)
            }
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .sharePicture($picture)
        .sheet(isPresented: $picking) { RoomSymbolPicker(room: live) }
        .sheet(isPresented: $managing) { RoomPeopleSheet(room: live, ids: ids) }
        .alert("Rename the room", isPresented: $renaming) {
            TextField(room.name, text: $newName)
            Button("Rename") { Task { nameSaid = await model.renameRoom(live, to: newName) ?? "" } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Everyone in it sees the new name.") }
        .task {
            if model.launch.screen == .roompeople { try? await Task.sleep(for: .seconds(0.8)); managing = true }
            if model.launch.screen == .roomsymbol { try? await Task.sleep(for: .seconds(0.8)); picking = true }
            guard model.launch.screen == .shareyear else { return }
            try? await Task.sleep(for: .seconds(1)); picture = .roomYear(room, Review.roomYear(today: Stamp.today()))
        }
        .confirmationDialog("Leave \(room.name)?", isPresented: $leaving, titleVisibility: .visible) {
            Button(ids.count <= 1 ? "Leave and close it" : "Leave", role: .destructive) {
                Task { if await model.leaveRoom(room) { dismiss() } }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text(ids.count <= 1 ? "You're the last one in it, so leaving closes the room for good." : "You can come back with the code.")
        }
        .confirmationDialog("Give \(room.name) a new code?", isPresented: $recoding, titleVisibility: .visible) {
            Button("New code") { Task { await model.newRoomCode(room) } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Everyone in it stays. The old code and any links you've sent stop working.")
        }
    }

    @ViewBuilder private func onNow(_ s: Snapshot) -> some View {
        let list = RoomBoard.onNow(s, roomId: room.id)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead(title: "On now") { Text("\(list.count) on the go").font(K.sub).foregroundStyle(K.secondary) }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(list, id: \.self) { n in
                            if let w = n.work ?? s.work(n.workId) {
                                NavigationLink(value: w) { PersonNowCard(now: n, snap: s, inStack: true) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    /// "mo and rue loved it": the room's best that you haven't got to, with Up next a tap away
    @ViewBuilder private func waiting(_ s: Snapshot) -> some View {
        let list = RoomBoard.waiting(s, roomId: room.id)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionHead(title: "Waiting on you") { Text("loved in here").font(K.sub).foregroundStyle(K.secondary) }
                    .padding(.bottom, 6)
                ForEach(list, id: \.workId) { item in
                    if let w = s.work(item.workId) { WaitingRow(item: item, work: w, snap: s) }
                }
            }
        }
    }

    @ViewBuilder private func lately(_ s: Snapshot) -> some View {
        let list = RoomBoard.lately(s, roomId: room.id)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionHead("Lately in here").padding(.bottom, 6)
                ForEach(list) { e in
                    if let w = e.work ?? s.work(e.workId) {
                        // to what they said about it, where you can answer
                        NavigationLink { EntryView(entry: e).environment(\.pushed, true) } label: {
                            HStack(spacing: 12) {
                                CharacterView(s.person(e.userId), size: 30)
                                Text(e.userId == s.me.id ? "You" : s.person(e.userId)?.handle ?? "someone").font(K.row).foregroundStyle(K.text)
                                    + Text("  \(s.named(w))").font(K.body).foregroundStyle(K.secondary)
                                Spacer(minLength: 8)
                                if model.held(e) != nil { HeldMark() } else { ScoreText(score: e.score, size: 15, colour: e.userId == s.me.id ? K.orangeText : K.text) }
                            }
                            .lineLimit(1)
                            .padding(.horizontal, K.gutter).padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// the code and the link, now the end of the page rather than all of it
    private var invite: some View {
        let room = live
        return VStack(spacing: 12) {
            if let code = room.code {
                HStack(spacing: 14) {
                    Cut(name: Symbols.room(room), size: 34).foregroundStyle(K.text)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("THE CODE").font(K.caption).foregroundStyle(K.secondary)
                        Text(code).font(.fit(size: 28, weight: .heavy)).kerning(4).foregroundStyle(K.text).textSelection(.enabled)
                    }
                    Spacer()
                    Button(copied ? "Copied" : "Copy") { UIPasteboard.general.string = code; copied = true; Haptics.done(); Task { try? await Task.sleep(for: .seconds(2)); copied = false } }
                        .font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text)
                        .padding(.horizontal, 16).frame(height: 36).background(Capsule().fill(K.raised))
                }
                .card(padding: 16)
                if mine {
                    Button("Give it a new code") { recoding = true }
                        .font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let url = model.inviteLink(room) {
                    ShareLink(item: url, message: Text("Come into \(room.name) on Print Run — this link takes you straight in. (Or join with the code \(code).)")) {
                        Text("Bring someone in")
                    }
                    .buttonStyle(.pill)
                }
            }
            let year = Review.roomYear(today: Stamp.today())
            if let snap = model.snapshot, !ShareCards.roomYear(snap, roomId: room.id, year: year).isEmpty {
                Button { Haptics.tap(); picture = .roomYear(room, year) } label: {
                    Label("Share our \(year)", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.greyPill)
            }
            Button("Leave \(room.name)") { leaving = true }
                .font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.red).padding(.top, 4)
        }
    }
}

/// who's in a room you opened, each with a way out of it
struct RoomPeopleSheet: View {
    @Environment(AppModel.self) private var model
    var room: Room
    var ids: [String]
    @State private var going: String?

    var body: some View {
        let s = model.snapshot
        let others = ids.filter { $0 != s?.me.id }
        VStack(alignment: .leading, spacing: 14) {
            Text("Who's in \(room.name)").font(K.title).foregroundStyle(K.text).padding(.top, 26)
            Text("You opened it, so you can take someone out. They can't come back with the code.")
                .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(others.enumerated()), id: \.element) { i, id in
                        if i > 0 { Hairline().padding(.leading, 58) }
                        HStack(spacing: 12) {
                            CharacterView(s?.person(id), size: FaceSize.row)
                            Text(s?.person(id)?.handle ?? "someone").font(K.row).foregroundStyle(K.text).lineLimit(1)
                            Spacer()
                            Button("Remove") { going = id }
                                .font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.red)
                                .padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(K.raised))
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 56)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).page()
        .confirmationDialog("Take \(going.flatMap { s?.person($0)?.handle } ?? "them") out of \(room.name)?",
                            isPresented: Binding(get: { going != nil }, set: { if !$0 { going = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let id = going { Task { await model.removeFromRoom(room, id) } } }
            Button("Not now", role: .cancel) {}
        } message: { Text("They leave the room and its code stops working for them. What they've logged stays theirs.") }
    }
}

/// the room's symbol: anyone in it picks one, and everyone sees it on the pill and the page
struct RoomSymbolPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var room: Room
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        let now = Symbols.room(model.snapshot?.rooms.first { $0.id == room.id } ?? room)
        VStack(alignment: .leading, spacing: 16) {
            Text("\(room.name)'s symbol").font(K.title).foregroundStyle(K.text).padding(.top, 26)
            Text("Everyone in the room sees it, and anyone in it can change it.").font(K.sub).foregroundStyle(K.secondary)
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(Symbols.rooms, id: \.self) { s in
                    Button { Task { await model.setRoomSymbol(room, s) }; dismiss() } label: {
                        Cut(name: s, size: 28).foregroundStyle(s == now ? K.onPill : K.text)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 14).fill(s == now ? K.pill : K.card))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s)
                    .accessibilityAddTraits(s == now ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDetents([.height(380)])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).page()
    }
}

/// one thing the room loved: who did, how much, and Up next
struct WaitingRow: View {
    @Environment(AppModel.self) private var model
    var item: RoomBoard.Waiting
    var work: Work
    var snap: Snapshot

    var body: some View {
        let queued = snap.inUpNext(work.id)
        let who = Feed.list(item.lovers.map { snap.person($0)?.handle ?? "someone" }, max: 3)
        HStack(spacing: 12) {
            NavigationLink(value: work) {
                HStack(spacing: 12) {
                    Poster(work: work, width: 44, radius: 5)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                        HStack(spacing: 6) {
                            FaceStack(people: item.lovers.prefix(3).map { snap.person($0) })
                            Text("\(who) loved it").font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            QueueButton(on: queued) { Task { await model.setUpNext(work, on: !queued) } }
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 6)
    }
}

/// the round plus that puts something on Up next, a bookmark once it's there
struct QueueButton: View {
    var on: Bool
    var action: () -> Void
    @Environment(\.paper) private var paper
    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "bookmark.fill" : "plus").contentTransition(.symbolEffect(.replace))
                .font(.system(size: 14, weight: .bold)).foregroundStyle(on ? K.onOrange : paper ? K.text : .black)
                .frame(width: 34, height: 34).background(Circle().fill(on ? K.orange : paper ? .clear : .white))
                .overlay { if paper, !on { Circle().strokeBorder(K.text, lineWidth: 1.2) } }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -5)
        .accessibilityLabel(on ? "In Up next" : "Add to Up next")
    }
}

/// a chip that starts something rather than picking something
struct AddChip: View {
    var text: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
                .padding(.horizontal, 14).frame(height: 34)
                .overlay(Capsule().strokeBorder(K.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .buttonStyle(.plain)
    }
}
