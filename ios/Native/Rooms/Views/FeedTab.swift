import SwiftUI
import RoomsKit

/// The Feed (renderPeople and the room's talk in index.html): your people's logs, newest
/// first. Two or more of them on one title is one row with everyone's face and score dealt
/// in; back-to-back bare logs fold into a line; anything with words is a full card with the
/// score said once, hearts and faces, and replies. Friends, or one room at a time.
struct FeedTab: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @AppStorage("feedRoom") private var room = ""
    @State private var adding = false
    @State private var opened: Room?
    /// where you'd got to last time, held while you're here (the mark moves on as you arrive)
    @State private var lastLook: Date?

    var body: some View {
        let all = room == Self.everyoneKey
        let roomId = snap.rooms.contains { $0.id == room } ? room : nil
        let rows = all ? Feed.everyone(model.everyone, me: snap.me.id).map { FeedRow.card($0) } : Feed.rows(Feed.entries(snap, room: roomId))
        VStack(alignment: .leading, spacing: 16) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(text: "Friends", on: roomId == nil && !all) { pick("") }
                    ForEach(snap.rooms) { r in Chip(text: r.name, on: roomId == r.id, symbol: Symbols.room(r)) { pick(r.id) } }
                    Chip(text: "Everyone", on: all) { pick(Self.everyoneKey) }
                    AddChip(text: "+ Room") { Haptics.tap(); adding = true }
                }
                .padding(.horizontal, K.gutter)
            }
            .scrollIndicators(.hidden)
            if let roomId, let r = snap.rooms.first(where: { $0.id == roomId }) {
                Button { Haptics.tap(); opened = r } label: { RoomStrip(room: r, snap: snap) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the room")
                // last month's awards, final, through the first week; this month's so far after
                // that (CI's shot always shows this month's)
                if let shown = Review.awardsShown(today: Stamp.today()) {
                    let ci = model.launch.screen == .awards
                    AwardsRow(snap: snap, room: r, month: ci ? String(Stamp.today().prefix(7)) : shown.month,
                              final: ci ? false : shown.final, daysLeft: shown.daysLeft)
                }
            }
            if rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    EmptyFace().padding(.bottom, 8)
                    Text("It's quiet in here").font(K.section).foregroundStyle(K.text)
                    Text(all ? "Nobody's posted anything public this week yet." : roomId == nil ? "When your people log something, it shows up here." : "When someone in the room logs something, it shows up here.")
                        .font(K.body).foregroundStyle(K.secondary)
                }
                .padding(.horizontal, K.gutter).padding(.top, 20)
            }
            if all && !rows.isEmpty {
                Text("Public posts from anyone this week, the most talked about first.")
                    .font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            let line = all ? nil : lastLook.flatMap { Feed.newLine(rows, me: snap.me.id, since: $0) }
            LazyVStack(spacing: 12) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    if i == line { NewLine() }
                    switch row {
                    case .group(let g): GroupCard(group: g)
                    case .line(let es): LogLine(entries: es)
                    case .card(let e): FeedCard(entry: e)
                    }
                }
                if !rows.isEmpty { CaughtUp() }
            }
            .padding(.horizontal, K.gutter)
        }
        .task(id: all) { if all { await model.loadEveryone() } }
        .sheet(isPresented: $adding) { NewRoomSheet() }
        .sheet(item: $opened) { r in
            NavigationStack {
                RoomSheet(room: r)
                    .navigationDestination(for: PersonRef.self) { PersonPage(id: $0.id) }
                    .navigationDestination(for: Work.self) { TitlePage(hit: $0) }
                    .navigationDestination(for: ListRef.self) { ListPage(listId: $0.id) }
                    .navigationDestination(for: CreatorRef.self) { CreatorPage(ref: $0) }
            }
            .tint(.white)
            // a title opened in here logs in here, and says so in here
            .overlay { ToastView(bottom: 24) }
            .sheet(item: Binding(get: { model.front == nil ? model.logging : nil }, set: { model.logging = $0 })) { LogSheet(target: $0) }
            .presentationDragIndicator(.visible)
            .presentationBackground(K.ground)
        }
        .onAppear {
            lastLook = model.feedMark
            model.feedSeen()
            // CI's shots of a room and of + Room
            switch model.launch.screen {
            case .room, .shareyear, .roomsymbol: opened = snap.rooms.first { $0.id == "r1" }
            case .newroom: adding = true
            default: break
            }
        }
    }

    static let everyoneKey = "everyone"

    private func pick(_ id: String) {
        Haptics.tap()
        withAnimation(.easeOut(duration: 0.2)) { room = id }
    }
}

/// the room's people across the top, so you know whose feed this is
private struct RoomStrip: View {
    var room: Room
    var snap: Snapshot
    var body: some View {
        let ids = snap.roomMembers.filter { $0.roomId == room.id }.sorted { ($0.joinedAt ?? "") < ($1.joinedAt ?? "") }.map(\.userId)
        HStack(spacing: 10) {
            HStack(spacing: -8) { ForEach(ids, id: \.self) { CharacterView(snap.person($0), size: FaceSize.small) } }
            Text(Feed.list(ids.map { $0 == snap.me.id ? "you" : snap.person($0)?.handle ?? "someone" }, max: 4))
                .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Text("Room").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(K.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.horizontal, K.gutter)
    }
}

// MARK: a title several of them logged

struct GroupCard: View {
    @Environment(AppModel.self) private var model
    var group: FeedGroup
    @State private var dealt = false

    /// "Heat", or "The Wire · Season 1" when it's episodes
    static func title(_ g: FeedGroup, show: Work?) -> String {
        let own = g.entries[0].work?.title ?? show?.title ?? ""
        guard let p = PartID(g.key) else { return own }
        return "\(show?.title ?? own) · \(p.name)"
    }

    var body: some View {
        let snap = model.snapshot
        let first = group.entries[0]
        let show = snap?.work(group.workId) ?? first.work
        let title = Self.title(group, show: show)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Poster(work: show ?? first.work, width: 58, radius: 6)
                    .modifier(Drift(seed: group.workId))
                    .onTapGesture { if let w = show ?? first.work { model.open(.title(w)) } }
                VStack(alignment: .leading, spacing: 10) {
                    Button { if let w = show ?? first.work { model.open(.title(w)) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                            Text([group.names(me: snap?.me.id ?? ""), group.scoreLine].compactMap { $0 }.joined(separator: " · "))
                                .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Array(group.entries.prefix(8).enumerated()), id: \.element.id) { i, e in
                                Face(entry: e, index: i, dealt: dealt)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            if let said = group.said {
                Button { model.open(.entry(said)) } label: {
                    (Text(model.name(said.userId) ?? "someone").bold() + Text(" “\(String(Feed.noteText(said.note).prefix(160)))”"))
                        .font(.system(size: 15)).foregroundStyle(K.text.opacity(0.9))
                        .multilineTextAlignment(.leading).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
        .onAppear { if !dealt { withAnimation { dealt = true } } }
    }
}

/// one person's face with their score under it, dealt in and counted up
private struct Face: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var entry: Entry
    var index: Int
    var dealt: Bool
    @State private var shown = 0

    var body: some View {
        Button { model.open(.entry(entry)) } label: {
            VStack(spacing: 4) {
                CharacterView(entry.profile ?? model.snapshot?.person(entry.userId), size: FaceSize.row)
                Text(shown > 0 ? Score.label(shown) : " ").font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(dealt || calm ? 1 : 0.3).opacity(dealt ? 1 : 0)
        .animation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.14 + Double(index) * 0.12), value: dealt)
        .task(id: dealt) {
            guard dealt, shown == 0 else { return }
            if calm { shown = entry.score; return }
            try? await Task.sleep(for: .seconds(0.14 + Double(index) * 0.12))
            let to = entry.score
            for n in 1...max(1, to) { shown = n; try? await Task.sleep(for: .milliseconds(420 / max(1, to))) }
            shown = to
        }
        .accessibilityLabel("\(model.name(entry.userId) ?? "someone"), \(Score.stars(entry.score)) stars")
    }
}

// MARK: bare logs, folded

struct LogLine: View {
    @Environment(AppModel.self) private var model
    var entries: [Entry]

    var body: some View {
        let e = entries[0]
        let verbs = Set(entries.compactMap { $0.work?.kind.verb.lowercased() })
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CharacterView(e.profile ?? model.snapshot?.person(e.userId), size: FaceSize.row)
                (Text(model.name(e.userId) ?? "someone").bold().foregroundColor(K.text)
                 + Text(" \(verbs.count == 1 ? verbs.first! : "logged")").foregroundColor(K.text)
                 + Text(" · \(Said.ago(e.createdAt))").foregroundColor(K.tertiary))
                    .font(.system(size: 15))
                Spacer()
            }
            ForEach(entries) { x in
                Button { model.open(.entry(x)) } label: {
                    HStack(spacing: 12) {
                        Poster(work: x.work, width: 30, radius: 4)
                        Text(x.work?.title ?? "").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                        Spacer()
                        ScoreText(score: x.score, size: 14, colour: K.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 14)
    }
}

// MARK: a full card

/// one person's log with something said: the title, the score once, what they loved, the
/// words, the line they kept, then who, hearts and faces, and replies
struct FeedCard: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    @State private var picture: ShareWhat?
    @State private var open = false
    @State private var shown = false

    var body: some View {
        let e = live
        let mine = e.userId == model.me?.id
        let note = e.note ?? ""
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CharacterView(e.profile ?? model.snapshot?.person(e.userId), size: FaceSize.row)
                Text(mine ? "you" : e.profile?.handle ?? "someone").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text)
                Text(Said.ago(e.createdAt)).font(.system(size: 14)).foregroundStyle(K.tertiary)
                Spacer()
                if mine {
                    if e.private == true { Tag(text: "just me") } else if e.roomOnly == true { Tag(text: "room only") }
                    if let w = e.work {
                        Button { picture = .log(e, w) } label: {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
                                .frame(width: 30, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Share as a picture")
                    }
                    Button("Edit") { if let w = e.work { model.openLog(LogTarget(work: w, edit: e)) } }
                        .buttonStyle(.quiet)
                } else {
                    PostMenu(entry: e)
                }
            }

            Button { if let w = e.work { model.open(.title(w)) } } label: {
                FeedLead(work: e.work, score: e.score)
            }
            .buttonStyle(.plain)

            if let dnf = e.didNotFinish, dnf != "Finished it" {
                Text([dnf, e.stoppedAt.map { "at " + $0 }].compactMap { $0 }.joined(separator: " "))
                    .font(K.caption).foregroundStyle(K.orange)
            }
            if !(e.loved ?? []).isEmpty {
                HStack(spacing: 8) {
                    ForEach((e.loved ?? []).prefix(3), id: \.self) { k in
                        HStack(spacing: 4) {
                            if let s = Symbols.reason(k) { Cut(name: s, size: 14) }
                            Text(k.hasPrefix("person:") ? String(k.dropFirst(7)) : k.replacingOccurrences(of: "the ", with: ""))
                        }
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(K.secondary)
                            .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(K.raised))
                    }
                }
            }

            if !note.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    NoteText(note: "“" + note + "”", shown: $shown, font: Self.quoteFont(note.count))
                        .lineLimit(open || note.count <= 210 ? nil : 5)
                    if note.count > 210 {
                        Button(open ? "Less" : "Read more") { withAnimation { open.toggle() } }.buttonStyle(.quiet)
                    }
                }
            }
            if let line = e.line, !line.isEmpty {
                Text(line).font(.system(size: 16, weight: .medium)).italic().foregroundStyle(K.text)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(K.kind(e.work?.kind ?? .film)).frame(width: 3) }
            }
            if let c = Feed.correction(e, mine: mine, today: Stamp.today()) {
                Text(c).font(K.sub).foregroundStyle(K.secondary)
            }

            let likes = Feed.likeLine(e, me: model.me?.id ?? "", name: { model.name($0) })
            // watched it with them? log it from here with their stars and bubbles
            let meToo = !mine && e.work != nil && model.snapshot?.myEntry(e.workId) == nil
            if !mine || likes != nil {
                HStack(spacing: 8) {
                    if !mine { ReactButton(entry: e).padding(.leading, -10) }
                    if let l = likes {
                        ReactedFaces(entry: e)
                        Text(l).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if meToo, let w = e.work {
                        Button {
                            Haptics.tap()
                            model.openLog(LogTarget(work: w, copy: e))
                        } label: {
                            Text("+ Me too").font(.system(size: 13, weight: .bold)).foregroundStyle(K.orange)
                                .padding(.horizontal, 12).frame(height: 30)
                                .background(Capsule().fill(K.orange.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Me too: log it with their stars")
                    }
                }
            }
            ReplyThread(entry: e)
        }
        .card()
        .sharePicture($picture)
    }

    /// under the big picture the words stay plain: short ones a touch larger (fp-q under fp-wide)
    static func quoteFont(_ n: Int) -> Font {
        n < 70 ? .system(size: 18, weight: .medium) : .system(size: 16)
    }

    /// the entry as the snapshot holds it now, so a reaction shows at once
    private var live: Entry {
        model.snapshot.flatMap { s in s.feed.first { $0.id == entry.id } ?? s.mine.first { $0.id == entry.id } }
            ?? model.everyone.first { $0.id == entry.id } ?? entry
    }
}

struct Tag: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
            .padding(.horizontal, 8).frame(height: 20).background(Capsule().strokeBorder(K.hairlineStrong))
    }
}

// MARK: hearts and faces

/// a heart is a tap; hold it to answer with a face instead
struct ReactButton: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    @State private var tray = false
    @State private var popT = 1.0
    @State private var burstT = 1.0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let mineR = entry.reactions?.first { $0.userId == model.me?.id }
        let k = mineR.map(ReactionKind.kind)
        Image(systemName: k.map(ReactionSymbol.symbol) ?? "heart")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(k.map(ReactionSymbol.colour) ?? K.secondary)
            .modifier(Play(t: popT, frames: Moves.heartPop))
            .frame(width: 40, height: 40)
            .overlay { HeartBurst(t: burstT, colour: ReactionSymbol.colour(k ?? "like")) }
            .contentShape(Rectangle())
            .onTapGesture { act("like") }
            .onLongPressGesture(minimumDuration: 0.35) { Haptics.tap(); tray = true }
            .popover(isPresented: $tray, arrowEdge: .bottom) {
                HStack(spacing: 6) {
                    ForEach(ReactionKind.kinds, id: \.self) { r in
                        Button { tray = false; act(r) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: ReactionSymbol.symbol(r)).font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(ReactionSymbol.colour(r))
                                    .frame(width: 46, height: 46)
                                    .background(Circle().fill(k == r ? K.raised : .clear))
                                Text(ReactionKind.name(r)).font(.system(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(K.card)
            }
            .accessibilityLabel(k == nil ? "Like this" : "\(ReactionKind.name(k!)). Tap to take it back")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Answer with a face") { tray = true }
    }

    private func act(_ r: String) {
        let had = entry.reactions?.first { $0.userId == model.me?.id }.map(ReactionKind.kind)
        if !calm {
            withAnimation(.linear(duration: 0.42)) { popT += 1 }
            // a new heart or face bursts; taking one back doesn't
            if had != r { withAnimation(.linear(duration: 0.7)) { burstT += 1 } }
        }
        Task { await model.react(entry, kind: r) }
    }
}

enum ReactionSymbol {
    static func symbol(_ k: String) -> String {
        switch k { case "laugh": "face.smiling.inverse"; case "wow": "exclamationmark.circle.fill"; case "cry": "drop.fill"; default: "heart.fill" }
    }
    static func colour(_ k: String) -> Color {
        switch k { case "laugh": K.likely; case "wow": Color(hex: 0xBF5AF2); case "cry": Color(hex: 0x64D2FF); default: K.orange }
    }
}

/// the faces of whoever answered with one, each with its mark
struct ReactedFaces: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var body: some View {
        let rs = (entry.reactions ?? []).prefix(3)
        HStack(spacing: -6) {
            ForEach(Array(rs.enumerated()), id: \.offset) { _, r in
                CharacterView(model.snapshot?.person(r.userId), size: FaceSize.small)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: ReactionSymbol.symbol(ReactionKind.kind(r)))
                            .font(.system(size: 8, weight: .bold)).foregroundStyle(ReactionSymbol.colour(ReactionKind.kind(r)))
                            .padding(2).background(Circle().fill(K.card))
                            .offset(x: 3, y: 3)
                    }
            }
        }
    }
}

// MARK: replies

/// the last two replies (or all of them), and a box to add yours
struct ReplyThread: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    @State private var all = false
    @State private var writing = false
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        let rs = (entry.replies ?? []).sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
        let shown = all ? rs : Array(rs.suffix(2))
        VStack(alignment: .leading, spacing: 10) {
            if rs.count > shown.count {
                Button("See all \(rs.count) replies") { withAnimation { all = true } }.buttonStyle(.quiet)
            }
            ForEach(shown) { r in ReplyRow(reply: r, entry: entry) }
            if writing {
                HStack(spacing: 8) {
                    TextField("", text: $text, prompt: Text(entry.userId == model.me?.id ? "Add to what you said" : "Reply to \(entry.profile?.handle ?? "them")").foregroundStyle(K.tertiary), axis: .vertical)
                        .font(.system(size: 15)).foregroundStyle(K.text).tint(K.orange)
                        .lineLimit(1...4)
                        .focused($focused)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(K.raised))
                    Button {
                        Task {
                            sending = true
                            if await model.reply(entry, body: text) { text = ""; writing = false }
                            sending = false
                        }
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 32, height: 32).background(Circle().fill(.white.opacity(text.isEmpty ? 0.35 : 1)))
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                    .accessibilityLabel("Send")
                }
                .onAppear { focused = true }
            } else {
                Button("Reply") { writing = true }
                    .buttonStyle(.quiet)
            }
        }
    }
}

private struct ReplyRow: View {
    @Environment(AppModel.self) private var model
    var reply: Reply
    var entry: Entry
    @State private var shown = false
    @State private var asking = false

    var body: some View {
        let mine = reply.userId == model.me?.id
        HStack(alignment: .top, spacing: 8) {
            CharacterView(reply.profile ?? model.snapshot?.person(reply.userId), size: FaceSize.small)
            (Text(mine ? "you" : reply.profile?.handle ?? "someone").bold() + Text(" ") + Text(Spoiler.hasOne(reply.body) && !shown ? Feed.noteText(reply.body) : Spoiler.plain(reply.body)))
                .font(.system(size: 14)).foregroundStyle(K.text.opacity(0.9))
                .onTapGesture { if Spoiler.hasOne(reply.body) { shown.toggle() } }
            Spacer(minLength: 0)
        }
        .contextMenu {
            if mine { Button("Take it back", role: .destructive) { Task { await model.deleteReply(reply, on: entry) } } }
            else { Button("Report this reply", systemImage: "flag") { asking = true } }
        }
        .sheet(isPresented: $asking) {
            ReportSheet(id: reply.userId, who: reply.profile?.handle ?? "them", entry: entry.id, what: "this reply", quoted: reply.body)
        }
    }
}

/// someone else's post: report it, or block them (guideline 1.2: flag content, block users)
struct PostMenu: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    @State private var reporting = false
    @State private var blocking = false
    var body: some View {
        let who = entry.profile?.handle ?? "them"
        Menu {
            Button("Report this post", systemImage: "flag") { reporting = true }
            Button("Block " + who, systemImage: "hand.raised", role: .destructive) { blocking = true }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(K.secondary)
                .frame(width: 32, height: 28).contentShape(Rectangle())
        }
        .accessibilityLabel("More about this post")
        .sheet(isPresented: $reporting) { ReportSheet(id: entry.userId, who: who, entry: entry.id, what: "this post") }
        .confirmationDialog("Block " + who + "?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block " + who, role: .destructive) { Task { _ = await model.block(entry.userId) } }
        } message: {
            Text("You won't see anything they write, and they won't see anything you write. You can undo this in settings.")
        }
    }
}

// MARK: one entry, on its own

/// what you get tapping a face: the whole of their log, and the way to the title
struct EntryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var entry: Entry
    @State private var shown = false
    @State private var reporting = false

    var body: some View {
        let e = model.snapshot.flatMap { s in s.feed.first { $0.id == entry.id } ?? s.mine.first { $0.id == entry.id } }
            ?? model.everyone.first { $0.id == entry.id } ?? entry
        let mine = e.userId == model.me?.id
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    Poster(work: e.work, width: 74)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.work?.title ?? "").font(K.title).foregroundStyle(K.text).lineLimit(3)
                        Text("\(mine ? "you" : e.profile?.handle ?? "") \((e.work?.kind.verb ?? "Logged").lowercased()) it \(Said.day(e.ratedOn))")
                            .font(K.sub).foregroundStyle(K.secondary)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 12) {
                    NavigationLink(value: PersonRef(id: e.userId)) {
                        CharacterView(e.profile ?? model.snapshot?.person(e.userId), size: FaceSize.row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(e.profile?.handle ?? "Their") page")
                    ScoreText(score: e.score, size: 30)
                    Spacer()
                    if !mine { ReactButton(entry: e).padding(.leading, -10) }
                }
                let ticks = (e.work?.kind.ticks ?? []).compactMap { e.context?[$0.key]?.string }
                if !ticks.isEmpty || !(e.loved ?? []).isEmpty {
                    Wrap(spacing: 8) {
                        ForEach(ticks + (e.loved ?? []).map { $0.hasPrefix("person:") ? String($0.dropFirst(7)) : $0 }, id: \.self) { t in
                            ReasonLabel(reason: t, size: 13).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text)
                                .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(K.raised))
                        }
                    }
                }
                if let n = e.note, !n.isEmpty {
                    NoteText(note: "“" + n + "”", shown: $shown, font: .system(size: 20, weight: .medium)).card()
                }
                if let line = e.line, !line.isEmpty {
                    Text(line).font(.system(size: 17, weight: .medium)).italic().foregroundStyle(K.text)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(K.kind(e.work?.kind ?? .film)).frame(width: 3) }
                }
                if let l = Feed.likeLine(e, me: model.me?.id ?? "", name: { model.name($0) }) {
                    HStack(spacing: 6) { ReactedFaces(entry: e); Text(l).font(K.sub).foregroundStyle(K.secondary) }
                }
                ReplyThread(entry: e)
                VStack(spacing: 10) {
                    if let w = e.work {
                        NavigationLink(value: w) { Text("Open \(w.title)") }.buttonStyle(GreyPillButtonStyle())
                    }
                    if mine, let w = e.work {
                        Button("Edit") { model.logging = LogTarget(work: w, edit: e) }.buttonStyle(.quiet)
                    } else if !mine {
                        Button("Report this") { reporting = true }.buttonStyle(.quiet)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, K.gutter).padding(.top, 54).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .sheet(isPresented: $reporting) { ReportSheet(id: entry.userId, who: entry.profile?.handle ?? "them", entry: entry.id, what: "this post") }
    }
}

/// a thin orange line where the posts you haven't seen end and the ones you have begin
struct NewLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(K.orange).frame(width: 18, height: 1.5)
            Text("NEW").font(.system(size: 12, weight: .heavy)).tracking(0.6).foregroundStyle(K.orange)
            Rectangle().fill(K.orange).frame(height: 1.5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Above here is new since you last looked")
    }
}
