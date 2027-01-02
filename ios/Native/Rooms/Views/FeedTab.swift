import SwiftUI
import RoomsKit
import UserNotifications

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
    /// the row that offers a room's notifications, until it's been answered
    @AppStorage("hearAnswered") private var hearAnswered = false
    /// the phone hasn't been asked: once it has, only its Settings can change the answer
    @State private var unasked = false
    /// how many forties of the feed are laid out
    @State private var pages = 1
    /// nobody to follow yet, so it opened on Everyone. Held while you're here: following someone
    /// from a post doesn't take the page out from under you
    @State private var alone: Bool
    /// CI's shot of it
    static var previewAlone = false

    init(snap: Snapshot) {
        self.snap = snap
        _alone = State(initialValue: Self.nobody(snap))
    }

    private static func nobody(_ s: Snapshot) -> Bool {
        previewAlone || StartState.alone(s)
    }

    var body: some View {
        let all = room == Self.everyoneKey || (alone && room.isEmpty)
        let roomId = snap.rooms.contains { $0.id == room } ? room : nil
        let key = roomId ?? ""
        let ended = snap.feedWhole || model.feedEnds.contains(key)
        let older = model.older[key] ?? []
        let logs = all ? [] : Feed.entries(snap, room: roomId, older: older, ended: ended)
        let week = Feed.weekAgo()
        let posts: [Entry] = all ? Feed.everyone(model.everyone, me: snap.me.id, week: week) : []
        let reachesBack = posts.contains { ($0.createdAt ?? $0.ratedOn) < week }
        let rows = all ? posts.map { FeedRow.card($0) } : Feed.pages(logs, count: pages)
        // nothing to show, and nothing more to look through
        let quiet = rows.isEmpty && (all ? model.everyoneIs == .done : ended)
        VStack(alignment: .leading, spacing: 16) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(text: "Friends", on: roomId == nil && !all) { alone = false; pick("") }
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
                if unasked, !hearAnswered, snap.members(of: roomId).count > 1 {
                    HearRow(room: r) { on in
                        withAnimation { hearAnswered = true }
                        // our words first, then the phone's own question
                        if on { Task { if await model.turnOnPush() { model.say("Notifications on") } } }
                    }
                }
                // last month's awards, final, through the first week; this month's so far after
                // that (CI's shot always shows this month's)
                if let shown = Review.awardsShown(today: Stamp.today()) {
                    let ci = model.launch.screen == .awards || model.launch.screen == .awardsall
                    // worked out from the whole month, never from whatever part of it the feed has
                    if let theirs = snap.feedWhole ? snap.feed : model.monthLogs[roomId] {
                        AwardsRow(snap: snap, room: r, logs: snap.mine + snap.myParts + theirs,
                                  month: ci ? String(Stamp.today().prefix(7)) : shown.month,
                                  final: ci ? false : shown.final, daysLeft: shown.daysLeft)
                    }
                }
            }
            if all, Self.nobody(snap) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Follow someone with good taste").font(K.row).foregroundStyle(K.text)
                        Text("Then this opens on them.").font(K.sub).foregroundStyle(K.secondary)
                    }
                    Button("Find someone") { model.peopleSearch = true; model.open(.search) }.buttonStyle(PillButtonStyle(wide: false))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 16, ground: K.panel)
                .padding(.horizontal, K.gutter)
            }
            if quiet {
                VStack(alignment: .leading, spacing: 6) {
                    EmptyFace().padding(.bottom, 8)
                    Text("It's quiet in here").font(K.section).foregroundStyle(K.text)
                    Text(all ? "Nobody's posted anything public yet." : roomId == nil ? "When your people log something, it shows up here." : "When someone in the room logs something, it shows up here.")
                        .font(K.body).foregroundStyle(K.secondary)
                }
                .padding(.horizontal, K.gutter).padding(.top, 20)
            }
            if all && rows.isEmpty && !quiet {
                if model.everyoneIs == .failed {
                    TryAgain(text: "Couldn't load what everyone's posted.") { Task { await model.loadEveryone() } }
                } else { HeadsLoading().frame(maxWidth: .infinity).padding(.top, 60) }
            }
            if all && !rows.isEmpty {
                Text(reachesBack
                     ? "Public posts from anyone, this week's first." : "Public posts from anyone this week, the most talked about first.")
                    .font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
            }
            let line = all ? nil : lastLook.flatMap { Feed.newLine(rows, me: snap.me.id, since: $0) }
            LazyVStack(spacing: 12) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    if i == line { NewLine() } else if i > 0, Flags.coverLight { Hairline() }
                    switch row {
                    case .group(let g): GroupCard(group: g)
                    case .line(let es): LogLine(entries: es)
                    case .card(let e): FeedCard(entry: e)
                    }
                }
                if !all && logs.count > pages * Feed.page {
                    HeadsLoading().padding(.vertical, 26).id(pages).onAppear { pages += 1 }
                } else if !all && !ended {
                    // the next lot is fetched as you reach the bottom
                    OlderLogs(room: roomId).id(key + (Feed.bottom(snap, older: older) ?? ""))
                } else if !rows.isEmpty { CaughtUp() }
            }
            .padding(.horizontal, K.gutter)
        }
        .lit(by: rows.first.flatMap { lead($0) }, tab: .feed)
        .task {
            // the demo never asks, but for CI's shot of the row
            if model.service.isDemo { unasked = model.launch.screen == .hear; return }
            unasked = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
        }
        .task(id: all) { if all { await model.loadEveryone() } }
        .task(id: "\(key)|\(snap.feed.first?.id ?? "")") {
            if let roomId, !snap.feedWhole { await model.loadMonth(roomId) }
        }
        .sheet(isPresented: $adding) { NewRoomSheet() }
        .sheet(item: $opened) { r in
            NavigationStack {
                RoomSheet(room: r)
                    .navigationDestination(for: PersonRef.self) { PersonPage(id: $0.id) }
                    .navigationDestination(for: Work.self) { TitlePage(hit: $0) }
                    .navigationDestination(for: ListRef.self) { ListPage(listId: $0.id) }
                    .navigationDestination(for: CreatorRef.self) { CreatorPage(ref: $0) }
            }
            .tint(K.text)
            // a title opened in here logs in here, and says so in here
            .overlay { ToastView(bottom: 24) }
            .sheet(item: Binding(get: { model.front == nil ? model.logging : nil }, set: { model.logging = $0 })) { LogSheet(target: $0) }
            .presentationDragIndicator(.visible)
            .presentationBackground(K.sheet).page()
        }
        .onAppear {
            alone = Self.nobody(snap)
            lastLook = model.feedMark
            model.feedSeen()
            // CI's shots of a room and of + Room
            switch model.launch.screen {
            case .room, .roomwants, .roomwantsask, .shareyear, .roomsymbol, .roompeople: opened = snap.rooms.first { $0.id == "r1" }
            case .newroom: adding = true
            default: break
            }
        }
    }

    /// the title a row leads with: the show, when it's a season of one
    private func lead(_ r: FeedRow) -> Work? {
        switch r {
        case .group(let g): snap.work(g.workId) ?? g.entries.first?.work
        case .line(let es): es.first.flatMap { snap.whole($0.work).work ?? $0.work }
        case .card(let e): snap.whole(e.work).work ?? e.work
        }
    }

    static let everyoneKey = "everyone"

    private func pick(_ id: String) {
        Haptics.tap()
        pages = 1
        withAnimation(.easeOut(duration: 0.2)) { room = id }
    }
}

/// the bottom of what's loaded: fetches the next lot when you get here
private struct OlderLogs: View {
    @Environment(AppModel.self) private var model
    var room: String?
    @State private var failed = false
    var body: some View {
        Group {
            if failed {
                TryAgain(text: "Couldn't load the older posts.") { failed = false }
            } else {
                HeadsLoading().padding(.vertical, 26)
                    // its own task: scrolling back up mustn't cancel it half way
                    .task { let ok = await Task { await model.loadOlder(room) }.value; failed = !ok }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TryAgain: View {
    var text: String
    var again: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Text(text).font(K.sub).foregroundStyle(K.secondary)
            Button("Try again", action: again).buttonStyle(GreyPillButtonStyle(wide: false))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
    }
}


/// a room with someone else in it, once: do you want to hear from it? (the owner's pick, 1A)
private struct HearRow: View {
    var room: Room
    var answer: (Bool) -> Void
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Hear from \(room.name)").font(K.row).foregroundStyle(K.text).lineLimit(2)
                Text("When someone finishes something.").font(K.sub).foregroundStyle(K.secondary)
                    .lineLimit(K.textScale > 1 ? 2 : 1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { Haptics.tap(); answer(true) } label: {
                Text("Turn on").font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.onPill).lineLimit(1).fixedSize()
                    .padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(K.pill))
            }
            .accessibilityLabel("Turn on notifications")
            Button { Haptics.tap(); answer(false) } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(K.secondary)
                    .frame(width: 30, height: 30).background(Circle().fill(K.raised))
                    .frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Don't show this")
        }
        .buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.panel))
        .padding(.horizontal, K.gutter)
    }
}

/// the room's people across the top, so you know whose feed this is
private struct RoomStrip: View {
    var room: Room
    var snap: Snapshot
    var body: some View {
        let ids = snap.roomMembers.filter { $0.roomId == room.id }.sorted { ($0.joinedAt ?? "") < ($1.joinedAt ?? "") }.map(\.userId)
        HStack(spacing: 10) {
            FaceStack(people: ids.map { snap.person($0) })
            Text(Feed.list(ids.map { $0 == snap.me.id ? "you" : snap.person($0)?.handle ?? "someone" }, max: 4))
                .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Text("Room").font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.secondary)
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
    @State private var all = false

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
        let me = snap?.me.id ?? ""
        let sayings = group.sayings
        // an average of scores you can't see yet would give them away
        let held = group.entries.contains { model.held($0) != nil }
        // seen it as well? log it from here, with your own stars
        let meToo = !PartID.isPart(group.key) && !group.entries.contains { $0.userId == me } && snap?.logged(group.key) == false
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Poster(work: show ?? first.work, width: 58, radius: 6)
                    .modifier(Drift(seed: group.workId))
                    .onTapGesture { if let w = show ?? first.work { model.open(.title(w)) } }
                VStack(alignment: .leading, spacing: 10) {
                    Button { if let w = show ?? first.work { model.open(.title(w)) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.fit(size: 17, weight: .bold)).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                            Text([group.names(me: me), held ? nil : group.scoreLine].compactMap { $0 }.joined(separator: " · "))
                                .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Array(group.entries.prefix(8).enumerated()), id: \.element.id) { i, e in
                                Face(entry: e, given: group.given(by: e), index: i, dealt: dealt)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            ForEach(all ? sayings : Array(sayings.prefix(2))) { SaidRow(entry: $0) }
            if (!all && sayings.count > 2) || meToo {
                HStack {
                    if !all && sayings.count > 2 {
                        Button("See all \(sayings.count)") { withAnimation { all = true } }.buttonStyle(.quiet)
                    }
                    Spacer(minLength: 0)
                    if meToo, let w = show ?? first.work { MeToo(label: "Me too") { model.openLog(LogTarget(work: w)) } }
                }
            }
        }
        .post()
        .onAppear { if !dealt { withAnimation { dealt = true } } }
    }
}

/// what one of them said about a title several of you logged, with its own heart and replies
private struct SaidRow: View {
    @Environment(AppModel.self) private var model
    var entry: Entry

    var body: some View {
        let e = model.live(entry)
        let mine = e.userId == model.me?.id
        let replies = e.replies?.count ?? 0, hearts = e.reactions?.count ?? 0
        if let h = model.held(e) {
            HStack(alignment: .top, spacing: 10) {
                WhoButton(entry: e, size: FaceSize.small)
                HeldNote(entry: e, held: h)
            }
        } else { HStack(alignment: .top, spacing: 10) {
            WhoButton(entry: e, size: FaceSize.small)
            VStack(alignment: .leading, spacing: 6) {
                Button { model.open(.entry(e)) } label: {
                    (Text(model.name(e.userId) ?? "someone").bold() + Text(" “\(String(Feed.noteText(e.note).prefix(160)))”"))
                        .font(.fit(size: 15)).foregroundStyle(K.text.opacity(0.9))
                        .multilineTextAlignment(.leading).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Button { model.open(.entry(e)) } label: {
                    Text(replies == 0 ? "Reply" : "\(replies) \(replies == 1 ? "reply" : "replies")")
                }
                .buttonStyle(.quiet)
            }
            VStack(spacing: 0) {
                if !mine { ReactButton(entry: e).padding(.top, -8) }
                if hearts > 0 {
                    HStack(spacing: 3) {
                        if mine { Image(systemName: "heart.fill").foregroundStyle(K.orange) }
                        Text("\(hearts)").monospacedDigit()
                    }
                    .font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.secondary)
                    .accessibilityLabel("\(hearts) \(hearts == 1 ? "reaction" : "reactions")")
                }
            }
        } }
    }
}

/// a head that opens its person's page
struct WhoButton: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var size: CGFloat = FaceSize.row
    var name: String?
    var body: some View {
        Button { model.open(entry.userId == model.me?.id ? .you : .person(entry.userId)) } label: {
            HStack(spacing: 10) {
                CharacterView(entry.profile ?? model.snapshot?.person(entry.userId), size: size)
                if let name { Text(name).font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(model.name(entry.userId) ?? entry.profile?.handle ?? "Their") page")
    }
}

private struct MeToo: View {
    var label: String
    var action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            Text("+ " + label).font(.fit(size: 13, weight: .bold)).foregroundStyle(K.orangeText)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(K.orange.opacity(0.16)))
                .contentShape(Rectangle().inset(by: -7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Me too: log it")
    }
}

/// one person's face with their score under it, dealt in and counted up; on a season, with
/// the episodes it's for
private struct Face: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var entry: Entry
    var given: (score: Int, bit: String?)
    var index: Int
    var dealt: Bool
    @State private var shown = 0

    var body: some View {
        let held = model.held(entry) != nil
        Button { model.open(.entry(entry)) } label: {
            VStack(spacing: 4) {
                CharacterView(entry.profile ?? model.snapshot?.person(entry.userId), size: FaceSize.row)
                if held { HeldMark() }
                else { Text(shown > 0 ? Score.label(shown) : " ").font(.fit(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(K.text) }
                if let bit = given.bit { Text(bit).font(.fit(size: 11, weight: .medium)).foregroundStyle(K.secondary) }
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(dealt || calm ? 1 : 0.3).opacity(dealt ? 1 : 0)
        .animation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.14 + Double(index) * 0.12), value: dealt)
        .task(id: dealt) {
            guard dealt, shown == 0 else { return }
            if calm { shown = given.score; return }
            try? await Task.sleep(for: .seconds(0.14 + Double(index) * 0.12))
            let to = given.score
            for n in 1...max(1, to) { shown = n; try? await Task.sleep(for: .milliseconds(420 / max(1, to))) }
            shown = to
        }
        .accessibilityLabel("\(model.name(entry.userId) ?? "someone"), " + (held ? "their score's hidden until you get there" : "\(Score.stars(given.score)) stars\(given.bit.map { ", " + $0 } ?? "")"))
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
                WhoButton(entry: e)
                (Text(model.name(e.userId) ?? "someone").bold().foregroundColor(K.text)
                 + Text(" \(verbs.count == 1 ? verbs.first! : "logged")").foregroundColor(K.text)
                 + Text(" · \(Said.ago(e.createdAt))").foregroundColor(K.tertiary))
                    .font(.fit(size: 15))
                Spacer()
            }
            ForEach(entries) { x in
                Button { model.open(.entry(x)) } label: {
                    HStack(spacing: 12) {
                        Poster(work: model.snapshot?.whole(x.work).work ?? x.work, width: 30, radius: 4)
                        Text(model.snapshot?.named(x.work) ?? "").font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                        Spacer()
                        if model.held(x) != nil { HeldMark() } else { ScoreText(score: x.score, size: 14, colour: K.secondary) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .post(padding: 14)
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
        let e = model.live(entry)
        let stranger = model.snapshot.map { !Feed.friendIds($0).contains(e.userId) } ?? false
        let mine = e.userId == model.me?.id
        let note = e.note ?? ""
        let held = model.held(e)
        let of: (work: Work?, part: String?) = model.snapshot?.whole(e.work) ?? (work: e.work, part: nil)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                WhoButton(entry: e, name: mine ? "you" : e.profile?.handle ?? "someone")
                Text(Said.ago(e.createdAt)).font(.fit(size: 14)).foregroundStyle(K.tertiary)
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
                    if stranger { Button("Follow") { Task { await model.setFollow(e.userId, on: true) } }.buttonStyle(.quiet) }
                    PostMenu(entry: e)
                }
            }

            Button { if let w = of.work { model.open(.title(w)) } } label: {
                if Flags.coverLight { CoverLead(work: of.work, score: held == nil ? e.score : nil, part: of.part) }
                else { FeedLead(work: of.work, score: held == nil ? e.score : nil, part: of.part) }
            }
            .buttonStyle(.plain)

            if let held { HeldNote(entry: e, held: held) } else { said(e, mine: mine, note: note) }
        }
        .post()
        .sharePicture($picture)
    }

    /// everything under the picture: what they loved, the words, hearts and replies
    @ViewBuilder private func said(_ e: Entry, mine: Bool, note: String) -> some View {
        Group {
            if let dnf = e.didNotFinish, dnf != "Finished it" {
                Text([dnf, e.stoppedAt.map { "at " + $0 }].compactMap { $0 }.joined(separator: " "))
                    .font(K.caption).foregroundStyle(K.orangeText)
            }
            if !(e.loved ?? []).isEmpty {
                HStack(spacing: 8) {
                    ForEach((e.loved ?? []).prefix(3), id: \.self) { k in
                        HStack(spacing: 4) {
                            if let s = Symbols.reason(k) { Cut(name: s, size: 14) }
                            Text(k.hasPrefix("person:") ? String(k.dropFirst(7)) : k.replacingOccurrences(of: "the ", with: ""))
                        }
                            .font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(K.raised))
                    }
                    if let n = e.loved?.count, n > 3 { Text("+\(n - 3)").font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.tertiary).fixedSize() }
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
                Text(line).font(.fit(size: 16, weight: .medium)).italic().foregroundStyle(K.text)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(K.kind(e.work?.kind ?? .film)).frame(width: 3) }
            }
            if let c = Feed.correction(e, mine: mine, today: Stamp.today()) {
                Text(c).font(K.sub).foregroundStyle(K.secondary)
            }

            let likes = Feed.likeLine(e, me: model.me?.id ?? "", name: { model.name($0) })
            // seen it as well? log it from here, starting from their stars and bubbles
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
                        MeToo(label: "Me too") { model.openLog(LogTarget(work: w, copy: e)) }
                    }
                }
            }
            ReplyThread(entry: e)
        }
    }

    /// under the big picture the words stay plain: short ones a touch larger (fp-q under fp-wide)
    static func quoteFont(_ n: Int) -> Font {
        n < 70 ? .fit(size: 18, weight: .medium) : .fit(size: 16)
    }
}

/// in place of what they said about a part you haven't reached: which part, where you are, and a
/// way to read it anyway
struct HeldNote: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var held: Ahead.Held
    var body: some View {
        let who = entry.profile?.handle ?? model.name(entry.userId) ?? "someone"
        let wrote = !(entry.note ?? "").isEmpty || !(entry.line ?? "").isEmpty
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(who) \(wrote ? "wrote about" : "rated") \(held.about)").font(.fit(size: 16, weight: .semibold)).foregroundStyle(K.text)
                Text(held.line).font(K.sub).foregroundStyle(K.secondary)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Show it") { Haptics.tap(); withAnimation(.easeOut(duration: 0.2)) { model.showAnyway(entry) } }
                .font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(K.raised))
                .contentShape(Rectangle().inset(by: -5))
                .buttonStyle(.plain)
                .accessibilityHint("It may give something away")
        }
    }
}

/// where a score would be, when it's waiting for you to get there
struct HeldMark: View {
    var body: some View {
        Image(systemName: "eye.slash").font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.tertiary)
            .frame(minHeight: 16)
            .accessibilityLabel("Hidden until you get there")
    }
}

struct Tag: View {
    var text: String
    var body: some View {
        Text(text).font(.fit(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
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
            .font(.fit(size: 20, weight: .semibold))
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
                                Text(ReactionKind.name(r)).font(.fit(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(K.card).page()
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
        HStack(spacing: 5) {
            ForEach(Array(rs.enumerated()), id: \.offset) { _, r in
                CharacterView(model.snapshot?.person(r.userId), size: FaceSize.small)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: ReactionSymbol.symbol(ReactionKind.kind(r)))
                            // white on its colour, with the card's own colour round it: an orange
                            // heart straight onto an orange head couldn't be seen
                            .font(.fit(size: 6.5, weight: .black)).foregroundStyle(.white)
                            .frame(width: 12, height: 12).background(Circle().fill(ReactionSymbol.colour(ReactionKind.kind(r))))
                            .padding(1.5).background(Circle().fill(K.card))
                            .offset(x: 5, y: 4)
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
                        .font(.fit(size: 15)).foregroundStyle(K.text).tint(K.orange)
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
                        Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(K.onPill)
                            .frame(width: 32, height: 32).background(Circle().fill(K.pill.opacity(text.isEmpty ? 0.35 : 1)))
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
                .font(.fit(size: 14)).foregroundStyle(K.text.opacity(0.9))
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
        let e = model.live(entry)
        let mine = e.userId == model.me?.id
        let held = model.held(e)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // the name opens it, so there's no wide button saying the name again
                if let w = model.snapshot?.whole(e.work).work ?? e.work {
                    NavigationLink(value: w) { top(e, mine: mine) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens \(w.title)")
                } else {
                    top(e, mine: mine)
                }
                HStack(spacing: 12) {
                    NavigationLink(value: PersonRef(id: e.userId)) {
                        CharacterView(e.profile ?? model.snapshot?.person(e.userId), size: FaceSize.row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(e.profile?.handle ?? "Their") page")
                    if held == nil { ScoreText(score: e.score, size: 30) }
                    Spacer()
                    if held != nil {} else if !mine { ReactButton(entry: e).padding(.leading, -10) }
                    else if let w = e.work { Chip(text: "Edit", on: false, ground: K.raised) { model.logging = LogTarget(work: w, edit: e) } }
                }
                if let held { HeldNote(entry: e, held: held).card() } else { said(e) }
                if !mine {
                    Button("Report this") { reporting = true }.buttonStyle(.quiet).padding(.top, 8)
                }
            }
            .padding(.horizontal, K.gutter).padding(.top, 54).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .sheet(isPresented: $reporting) { ReportSheet(id: entry.userId, who: entry.profile?.handle ?? "them", entry: entry.id, what: "this post") }
    }

    /// what they picked and wrote, who answered, and the replies
    @ViewBuilder private func said(_ e: Entry) -> some View {
        let ticks = (e.work?.kind.ticks ?? []).compactMap { e.context?[$0.key]?.string }
        if !ticks.isEmpty || !(e.loved ?? []).isEmpty {
            Wrap(spacing: 8) {
                ForEach(ticks + (e.loved ?? []).map { $0.hasPrefix("person:") ? String($0.dropFirst(7)) : $0 }, id: \.self) { t in
                    ReasonLabel(reason: t, size: 13).font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.text)
                        .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(K.raised))
                }
            }
        }
        if let n = e.note, !n.isEmpty {
            NoteText(note: "“" + n + "”", shown: $shown, font: .fit(size: 20, weight: .medium)).card()
        }
        if let line = e.line, !line.isEmpty {
            Text(line).font(.fit(size: 17, weight: .medium)).italic().foregroundStyle(K.text)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(K.kind(e.work?.kind ?? .film)).frame(width: 3) }
        }
        if let l = Feed.likeLine(e, me: model.me?.id ?? "", name: { model.name($0) }) {
            HStack(spacing: 10) { ReactedFaces(entry: e); Text(l).font(K.sub).foregroundStyle(K.secondary) }
        }
        ReplyThread(entry: e)
    }

    private func top(_ e: Entry, mine: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Poster(work: model.snapshot?.whole(e.work).work ?? e.work, width: 74)
            VStack(alignment: .leading, spacing: 4) {
                (Text(model.snapshot?.named(e.work) ?? e.work?.title ?? "").font(K.title).foregroundColor(K.text)
                    + Text("\u{00A0}") + Text(Image(systemName: "chevron.right")).font(.fit(size: 16, weight: .semibold)).foregroundColor(K.secondary))
                    .lineLimit(3).multilineTextAlignment(.leading)
                Text("\(mine ? "you" : e.profile?.handle ?? "") \((e.work?.kind.verb ?? "Logged").lowercased()) it \(Said.day(e.ratedOn))")
                    .font(K.sub).foregroundStyle(K.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// a thin orange line where the posts you haven't seen end and the ones you have begin
struct NewLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(K.orange).frame(width: 18, height: 1.5)
            Text("NEW").font(.fit(size: 12, weight: .heavy)).tracking(0.6).foregroundStyle(K.orangeText)
            Rectangle().fill(K.orange).frame(height: 1.5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Above here is new since you last looked")
    }
}
