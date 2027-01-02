import SwiftUI
import RoomsKit

/// An invite tapped in a chat: the room's name and who's in it, then Join
struct InviteOffer: Identifiable { var code: String; var peek: RoomPeek?; var id: String { code } }

extension AppModel {
    /// a link that opened the app: an invite, someone's page, a title or a run
    func openLink(_ url: URL) {
        guard let link = DeepLink.parse(url) else { return }
        guard phase == .ready else { heldLink = link; return }
        Task { await follow(link) }
    }

    /// once you're signed in, the link you came in on
    func followHeld() async {
        guard let l = heldLink else { return }
        heldLink = nil
        await follow(l)
    }

    func follow(_ link: DeepLink) async {
        switch link {
        case .join(let code):
            if snapshot?.rooms.contains(where: { $0.code?.uppercased() == code }) == true {
                say("You're already in it"); tab = .feed; return
            }
            let peek = await service.peekRoom(code: code)
            front = nil
            invite = InviteOffer(code: code, peek: peek)
        case .person(let handle):
            guard let id = await service.personId(handle: handle) else { say("Couldn't find \(handle)"); return }
            front = id == me?.id ? .you : .person(id)
        case .work(let id):
            if let w = work(id) { front = .title(w); return }
            let kind = Kind(rawValue: String(id.prefix { $0 != ":" })) ?? .film
            let w = await catalog.detail(Work(id: id, kind: kind, title: ""))
            if w.title.isEmpty { say("Couldn't open that"); return }
            front = .title(w)
        case .room(let id):
            // a notification brings you here, so what it's about has to be: it's all read again
            let here = snapshot?.rooms.contains { $0.id == id } == true
            if here { UserDefaults.standard.set(id, forKey: "feedRoom"); front = nil; tab = .feed }
            await freshen(5)
            if !here {
                let joined = snapshot?.rooms.contains { $0.id == id } == true
                UserDefaults.standard.set(joined ? id : "", forKey: "feedRoom")
                front = nil; tab = .feed
            }
        case .bell:
            front = .notes
            await freshen(5)
        case .year:
            // on offer in December and January, as on your page
            guard let y = Review.storyYear(today: Stamp.today()) else { front = .you; return }
            front = nil; yearStoryAt = nil; yearStory = y
        case .run(let id):
            // the page fetches it if it isn't here yet
            front = .list(id)
        }
    }
}

/// "Join The Pit": the faces, who's in, and one button
struct InviteSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var offer: InviteOffer
    @State private var problem: String?
    @State private var joining = false

    var body: some View {
        VStack(spacing: 14) {
            if let p = offer.peek {
                HStack(spacing: -10) {
                    ForEach(Array(p.handles.prefix(5).enumerated()), id: \.offset) { i, h in
                        CharacterView(model.snapshot?.people.values.first { $0.handle == h } ?? Profile(id: h, handle: h), size: 58)
                            .zIndex(Double(10 - i))
                    }
                }
                .padding(.top, 30)
                Text(p.name).font(.fit(size: 30, weight: .heavy)).foregroundStyle(K.text).multilineTextAlignment(.center)
                Text(Feed.list(p.handles, max: 4) + " · \(p.members) \(p.members == 1 ? "person" : "people")")
                    .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
            } else {
                Text("Join a room").font(.fit(size: 30, weight: .heavy)).foregroundStyle(K.text).padding(.top, 30)
                Text("With the code \(offer.code)").font(K.sub).foregroundStyle(K.secondary)
            }
            if let problem { Text(problem).font(K.sub).foregroundStyle(K.orangeText).multilineTextAlignment(.center) }
            Button {
                joining = true
                Task {
                    problem = await model.joinRoom(offer.code)
                    joining = false
                    if problem == nil { model.tab = .feed; dismiss() }
                }
            } label: { Text(offer.peek.map { "Join \($0.name)" } ?? "Join").lineLimit(1) }
            .buttonStyle(PillButtonStyle())
            .disabled(joining)
            .padding(.top, 8)
            Button("Not now") { dismiss() }.buttonStyle(.quiet)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        .presentationDetents([.height(380)])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).page()
    }
}
