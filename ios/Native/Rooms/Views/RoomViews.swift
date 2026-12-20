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
                 : "You, a few friends and a six-character code. You can be in three\(n > 0 ? "; you're in \(n == 1 ? "one" : "two")" : "").")
                .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
            Button("Open a room") { text = ""; asking = .open }.buttonStyle(.pill).disabled(n >= AppModel.roomLimit).padding(.top, 6)
            Button("Join with a code") { text = ""; asking = .join }.buttonStyle(.greyPill)
            if !said.isEmpty { Text(said).font(K.sub).foregroundStyle(K.orange).multilineTextAlignment(.center) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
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

/// the room: who's in it, the code, the link, and leaving
struct RoomSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var room: Room
    @State private var leaving = false
    @State private var copied = false
    @State private var picture: ShareWhat?

    var body: some View {
        let s = model.snapshot
        let ids = (s?.roomMembers ?? []).filter { $0.roomId == room.id }.sorted { ($0.joinedAt ?? "") < ($1.joinedAt ?? "") }.map(\.userId)
        let names = ids.map { $0 == s?.me.id ? "you" : s?.person($0)?.handle ?? "someone" }
        ScrollView {
            VStack(spacing: 16) {
                Text(room.name).font(K.title).foregroundStyle(K.text).padding(.top, 28)
                HStack(spacing: 10) {
                    ForEach(ids, id: \.self) { id in
                        if id == s?.me.id { CharacterView(s?.me, size: FaceSize.card) }
                        else {
                            NavigationLink(value: PersonRef(id: id)) { CharacterView(s?.person(id), size: FaceSize.card) }.buttonStyle(.plain)
                        }
                    }
                }
                Text(Feed.list(names, max: 6) + " · \(ids.count) \(ids.count == 1 ? "person" : "people")")
                    .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                if let code = room.code {
                    VStack(spacing: 4) {
                        Text("THE CODE").font(K.caption).foregroundStyle(K.secondary)
                        Text(code).font(.system(size: 40, weight: .heavy)).kerning(6).foregroundStyle(K.text).textSelection(.enabled)
                        Text("They put this into Join with a code.").font(K.sub).foregroundStyle(K.secondary)
                    }
                    .frame(maxWidth: .infinity).card(padding: 18)
                    if let url = model.inviteLink(room) {
                        ShareLink(item: url, message: Text("Come into \(room.name) on Print Run — this link takes you straight in. (Or join with the code \(code).)")) {
                            Text("Send the link")
                        }
                        .buttonStyle(.pill)
                    }
                    Button(copied ? "Copied" : "Copy the code") {
                        UIPasteboard.general.string = code; copied = true; Haptics.done()
                    }
                    .buttonStyle(.greyPill)
                }
                if let snap = s, !ShareCards.roomYear(snap, roomId: room.id, year: String(Stamp.today().prefix(4))).isEmpty {
                    Button { Haptics.tap(); picture = .roomYear(room) } label: {
                        Label("Share our \(String(Stamp.today().prefix(4)))", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.greyPill)
                }
                Button("Leave \(room.name)") { leaving = true }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: 0xFF453A)).padding(.top, 4)
            }
            .padding(.horizontal, K.gutter).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .sharePicture($picture)
        .task {
            guard model.launch.screen == .shareyear else { return }
            try? await Task.sleep(for: .seconds(1)); picture = .roomYear(room)
        }
        .confirmationDialog("Leave \(room.name)?", isPresented: $leaving, titleVisibility: .visible) {
            Button(ids.count <= 1 ? "Leave and close it" : "Leave", role: .destructive) {
                Task { await model.leaveRoom(room); dismiss() }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text(ids.count <= 1 ? "You're the last one in it, so leaving closes the room for good." : "You can come back with the code.")
        }
    }
}

/// a chip that starts something rather than picking something
struct AddChip: View {
    var text: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
                .padding(.horizontal, 14).frame(height: 34)
                .overlay(Capsule().strokeBorder(K.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .buttonStyle(.plain)
    }
}
