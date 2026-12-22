import SwiftUI
import RoomsKit

// HOME. What you're in the middle of leads as a still you can act on, unless something has
// sat too long, and then Home asks once whether you finished it; what your people are in
// the middle of runs under it; then Tonight, Out this week and your people; then For you,
// from your people, Popular and Coming out (HomeMore.swift); Your month is a sheet once a month
// (renderHome, heroNowHTML, askHTML, homeNowFriends and paintForYou in index.html).

struct HomeTab: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    @AppStorage("monthReviewed") private var reviewed = ""
    @State private var review: MonthSoFar?
    /// put on Up next from For you just now: they stay, ticked, rather than vanish under your thumb
    @State private var added: Set<String> = []

    /// what you're on, newest first, whole things only
    private var go: [Now] {
        snap.nows.filter { $0.userId == snap.me.id && !PartID.isPart($0.workId) && ($0.work ?? snap.work($0.workId)) != nil }
            .sorted { ($0.updatedAt ?? $0.startedOn ?? "") > ($1.updatedAt ?? $1.startedOn ?? "") }
    }

    var body: some View {
        // the row's × hides one for a week; the count above still has it
        let go = Array(self.go.filter { !model.nowIsHidden($0.workId) }.prefix(6))
        let start = StartState(snap)
        let stale = start == nil ? Stale.now(snap, today: Stamp.today(), snoozed: model.staleSnoozes) : nil
        let askHero = stale != nil && stale?.workId == go.first?.workId
        // each title once, in the highest section that wants it. New episodes and what your
        // people are on are news about a title, so they can say one again
        let whys = Lists.whys(snap, pool: model.listPool)
        let ai = start == nil ? model.picks.first.flatMap { model.pickWorks[$0.id]?.id } : nil
        let queued = Set(snap.upNext.map(\.workId)).subtracting(added)
        let forYou = Picks.home(snap, today: Stamp.today(), whys: whys, without: queued.union([ai].compactMap { $0 }))
        let shown = Set(forYou.map(\.work.id) + [ai].compactMap { $0 })
        VStack(alignment: .leading, spacing: 30) {
            HomeHero(start: start, onTheGo: self.go.count, upNext: Library.waiting(snap, today: Stamp.today()), handle: snap.me.handle)
            if let start {
                let room = StartState.preview != nil ? nil : snap.rooms.first
                StartSteps(state: start, room: room, members: room.map { snap.members(of: $0.id).count } ?? 0)
            }
            if let n = stale, let w = n.work ?? snap.work(n.workId) {
                AskCard(now: n, work: w, hero: askHero).id("ask:" + w.id)
            }
            // what your AI sent, one at a time
            if start == nil, let p = model.picks.first {
                PickRow(pick: p, work: model.pickWorks[p.id]).id("pick:" + p.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let first = go.first, !askHero, let w = first.work ?? snap.work(first.workId) {
                NowRow(now: first, work: w).id("now:" + w.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if go.count > 1 { AlsoOnTheGo(nows: Array(go.dropFirst()), snap: snap) }
            TonightCard(snap: snap).id("tonight")
            // the next thing to start comes before news: For you right under Tonight
            ForYou(snap: snap, picks: forYou, whys: whys) { added.insert($0) }.id("foryou")
            OutThisWeek(snap: snap)
            PeopleNow(snap: snap)
            PopularRow(snap: snap, without: shown.union(queued)).id("popular")
            ComingOut(snap: snap, without: shown).id("soon")
        }
        // the month just gone, once, in the first week of the next (CI's -screen month asks for it)
        .task(id: snap.mine.count) {
            try? await Task.sleep(for: .seconds(1.2))
            guard review == nil, model.front == nil, model.logging == nil else { return }
            let today = Stamp.today()
            review = model.launch.screen == .month ? MonthReview.gone(snap, today: today) : MonthReview.due(snap, today: today, shown: reviewed)
        }
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } }),
               onDismiss: { reviewed = MonthReview.key(Stamp.today()) }) {
            if let m = review { MonthReview(m: m, snap: snap) }
        }
    }
}

/// "Thursday", then how much is on the go and up next, as big as the page will take
struct HomeHero: View {
    /// one line of the headline: the word fills the width, whatever its length (fitWord)
    /// a headline line; the second one slams in just after the first (wordSlam in index.html)
    static func big(_ s: String, _ c: Color, line: Int = 0) -> some View {
        Text(s).font(.system(size: 52, weight: .bold)).tracking(-1.6).foregroundStyle(c)
            .lineLimit(1).minimumScaleFactor(0.55).frame(height: 56, alignment: .leading)
            .modifier(Intro(frames: Moves.slam, duration: 0.5, delay: 0.05 + Double(line) * 0.12, anchor: .leading))
    }

    var start: StartState?
    var onTheGo: Int
    var upNext: Int
    var handle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let start {
                Text("Welcome, \(handle)").font(.system(size: 17, weight: .semibold)).foregroundStyle(K.secondary)
                    .padding(.bottom, 6)
                Self.big("Two things to start.", K.text)
                Self.big("\(start.done) of 2 done.", K.secondary, line: 1)
            } else {
                Text(Date().formatted(.dateTime.weekday(.wide))).font(.system(size: 17, weight: .semibold)).foregroundStyle(K.secondary)
                    .padding(.bottom, 6)
                Self.big(onTheGo > 0 ? "\(onTheGo) on the go." : "Nothing on the go.", K.text)
                if upNext > 0 { Self.big("\(upNext) up next.", K.secondary, line: 1) }
            }
        }
        .padding(.horizontal, K.gutter)
        .accessibilityElement(children: .combine)
    }
}

// MARK: getting started

/// a new person's Home is two steps, not an empty page: log three things, and get one
/// friend in. It goes for good once both are done (startState).
struct StartState: Equatable {
    var logs: Int
    var friend: Bool
    var done: Int { (logs >= 3 ? 1 : 0) + (friend ? 1 : 0) }

    /// CI's shot of a new arrival's Home: one log, nobody in
    static var preview: StartState?
    init(logs: Int, friend: Bool) { self.logs = logs; self.friend = friend }

    init?(_ s: Snapshot) {
        if let p = Self.preview { self = p; return }
        if UserDefaults.standard.bool(forKey: "startDone") { return nil }
        let logs = Set(s.mine.filter { !PartID.isPart($0.workId) }.map(\.workId)).count
        let friend = s.rooms.contains { s.members(of: $0.id).count > 1 }
        if logs >= 3 && friend { UserDefaults.standard.set(true, forKey: "startDone"); return nil }
        self.logs = min(3, logs); self.friend = friend
    }
}

struct StartSteps: View {
    @Environment(AppModel.self) private var model
    var state: StartState
    var room: Room?
    var members: Int
    @State private var roomSheet = false

    var body: some View {
        VStack(spacing: 0) {
            // your people first: everything else in the app is better with them in it
            people
            Hairline().padding(.leading, 62)
            Button { model.open(.search) } label: {
                StepRow(n: 2, title: "Log three things you loved", sub: "Films, shows, books or games. Your stars teach Print Run your taste.",
                        have: state.logs, of: 3)
            }
            Button { model.open(.importer) } label: {
                Text("Or bring your log from Letterboxd, Goodreads or Steam")
                    .font(K.sub).foregroundStyle(K.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 62).padding(.trailing, 16).padding(.bottom, 14).padding(.top, -6)
                    .contentShape(Rectangle())
            }
        }
        .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
        .padding(.horizontal, K.gutter)
        .buttonStyle(.plain)
        .sheet(isPresented: $roomSheet) { NewRoomSheet() }
    }

    /// no room: open one or join one. A room with only you in it: send its link. Either way,
    /// or find someone by name
    @ViewBuilder private var people: some View {
        let inRoom = room != nil
        let sub = state.friend ? "You're in \(room?.name ?? "your room") with \(max(1, members - 1)) more."
            : inRoom ? "Send \(room?.name ?? "your room")'s link. Their logs fill your Feed, and For you starts picking for you both."
            : "A room is you and a few friends whose taste you trust. Their logs fill your Feed."
        VStack(alignment: .leading, spacing: 0) {
            StepRow(n: 1, title: "Bring your people in", sub: sub, have: state.friend ? 1 : 0, of: 1)
            if !state.friend {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let room, let url = model.inviteLink(room) {
                            ShareLink(item: url, message: Text("Come into \(room.name) on Print Run — this link takes you straight in.")) {
                                Text("Send the link").lineLimit(1).fixedSize()
                            }
                            .buttonStyle(PillButtonStyle(wide: false))
                        } else {
                            Button { roomSheet = true } label: { Text("Open a room").lineLimit(1).fixedSize() }
                                .buttonStyle(PillButtonStyle(wide: false))
                            Button { roomSheet = true } label: { Text("Join one").lineLimit(1).fixedSize() }
                                .buttonStyle(GreyPillButtonStyle(wide: false))
                        }
                    }
                    Button("Or find someone by name") { model.peopleSearch = true; model.open(.search) }
                        .font(K.sub).foregroundStyle(K.orange)
                }
                .padding(.leading, 62).padding(.trailing, 16).padding(.bottom, 16).padding(.top, -4)
            }
        }
    }
}

struct StepRow: View {
    var n: Int
    var title: String
    var sub: String
    var have: Int
    var of: Int

    var body: some View {
        let ok = have >= of
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(ok ? K.orange : K.raised)
                Text(ok ? "✓" : "\(n)").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(K.row).foregroundStyle(ok ? K.secondary : K.text).strikethrough(ok)
                Text(sub).font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
                if of > 1 && !ok { Meter(fraction: Double(have) / Double(of)).padding(.top, 4) }
            }
            Spacer(minLength: 0)
            if !ok {
                (Text("\(have)").font(.system(size: 20, weight: .bold)) + Text("/\(of)").font(K.sub).foregroundColor(K.secondary))
                    .foregroundStyle(K.text).monospacedDigit()
            }
        }
        .padding(16)
        .contentShape(Rectangle())
    }
}

/// a thin bar of how far through
struct Meter: View {
    var fraction: Double
    var colour: Color = K.orange
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(colour).frame(width: max(height, g.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: finished it?

/// "7 Nov", "yesterday", "today" (when)
func dayMonth(_ day: String?) -> String {
    guard let day, let d = Stamp.date(day) else { return "" }
    let cal = Calendar.current
    if cal.isDateInToday(d) { return "today" }
    if cal.isDateInYesterday(d) { return "yesterday" }
    return "\(cal.component(.day, from: d)) \(d.formatted(.dateTime.month(.abbreviated)))"
}

/// One question when something you're on stops moving, answered here: drag across the stars
/// and it's logged, or say not yet, or that you gave up (askHTML, wireAsk)
struct AskCard: View {
    @Environment(AppModel.self) private var model
    var now: Now
    var work: Work
    var hero: Bool
    @State private var score = 0
    @State private var busy = false

    private var progress: RoomsKit.Progress? { Progress.of(now.at, work: work) }
    private var next: String? { hero && work.kind == .tv ? progress?.next : nil }

    private var kick: String {
        if hero, work.kind == .tv, let s = progress?.season, let e = progress?.episode {
            return "Season \(s) · episode \(e) · since \(dayMonth(now.startedOn))"
        }
        return "You've been \(work.kind.nowVerb.lowercased()) this since \(dayMonth(now.startedOn))"
    }

    /// a slim row, not a picture card (the owner's pick, A): cover, the question, small stars
    /// to drag, Watched E7 for a show; × hides it till next week, and a long press can say you gave up
    var body: some View {
        HStack(spacing: 12) {
            Poster(work: work, width: 40, radius: 5)
                .onTapGesture { model.open(.title(work)) }
            VStack(alignment: .leading, spacing: 3) {
                Text(busy ? "Logging it…" : score > 0 ? "\(Score.label(score)) · let go to log it" : "Finished \(work.title)?")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .onTapGesture { model.open(.title(work)) }
                AskStars(score: $score, busy: busy, size: 22) { Task { await log() } }
            }
            Spacer(minLength: 4)
            if let next {
                Button("Watched \(next.replacingOccurrences(of: #"^S\d+\s*"#, with: "", options: .regularExpression))") {
                    Task { await model.watched(work, next: next) }
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(.white))
                .buttonStyle(.plain)
                .disabled(busy)
            }
            Button { withAnimation(.spring(duration: 0.3)) { model.askLater(work) } } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(K.secondary)
                    .frame(width: 28, height: 28).background(Circle().fill(K.raised))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide till next week")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contextMenu {
            Button { withAnimation { model.askLater(work) } } label: { Label("Hide till next week", systemImage: "clock") }
            Button { Task { await model.askStop(work) } } label: { Label("I gave up on it", systemImage: "xmark.circle") }
        }
        .padding(.horizontal, K.gutter)
    }

    private func log() async {
        guard score > 0, !busy else { return }
        busy = true
        let ok = await model.askLog(work, score: score)
        if !ok { busy = false; score = 0 }
    }
}

/// five big stars: drag across, let go to log
struct AskStars: View {
    @Binding var score: Int
    var busy: Bool
    var size: CGFloat = 46
    var letGo: () -> Void
    private var gap: CGFloat { size * 0.17 }

    var body: some View {
        let fill = Score.fill(score)
        HStack(spacing: gap) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: fill[i] >= 1 ? "star.fill" : fill[i] > 0 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size - 8, weight: .semibold))
                    .foregroundStyle(fill[i] > 0 ? K.orange : K.tertiary)
                    .frame(width: size, height: size)
                    .scaleEffect(fill[i] > 0 && !busy ? 1.04 : 1)
                    .modifier(Land(on: fill[i] > 0))
                    .modifier(Intro(frames: Moves.starIn, duration: 0.36, delay: 0.15 + Double(i) * 0.06))
            }
        }
        .opacity(busy ? 0.5 : 1)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard !busy else { return }
                let s = max(1, min(10, Int((v.location.x / (size * 5 + gap * 4) * 10).rounded(.up))))
                if s != score { score = s; Haptics.tap() }
            }
            .onEnded { _ in if !busy { letGo() } })
        .animation(.spring(duration: 0.2), value: score)
        .accessibilityElement()
        .accessibilityLabel("Your stars")
        .accessibilityValue(score == 0 ? "Not rated" : "\(Score.stars(score)) stars")
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: score = score == 0 ? 2 : min(10, score + 1)
            case .decrement: score = max(0, score - 1)
            default: break
            }
        }
        .accessibilityAction(named: "Log it") { letGo() }
    }
}

// MARK: what you're on

/// a still you can act on: Watched E7 for a show, Update for a book, Finished for the rest
/// what you're on, as one slim row like "Finished it?" (the owner's pick): cover, where you're
/// up to, the one button (Watched E7, Update, Finished), and × to hide it for a week
struct NowRow: View {
    @Environment(AppModel.self) private var model
    var now: Now
    var work: Work
    @State private var ticked = false

    var body: some View {
        let pr = Progress.of(now.at, work: work)
        let next = work.kind == .tv ? pr?.next : nil
        let short = next?.replacingOccurrences(of: #"^S\d+\s*"#, with: "", options: .regularExpression)
        HStack(spacing: 12) {
            Poster(work: work, width: 40, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(kick(pr)).font(.system(size: 12, weight: .semibold)).foregroundStyle(K.secondary).lineLimit(1)
                Text(work.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let p = pr?.percent { Meter(fraction: Double(p) / 100, colour: K.orange, height: 4).frame(maxWidth: 120).padding(.top, 2) }
            }
            Spacer(minLength: 4)
            action(next: next, short: short)
            Button { withAnimation(.spring(duration: 0.3)) { model.hideNow(work) } } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(K.secondary)
                    .frame(width: 28, height: 28).background(Circle().fill(K.raised))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide till next week")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { model.open(.title(work)) }
        .contextMenu {
            Button { withAnimation { model.hideNow(work) } } label: { Label("Hide till next week", systemImage: "clock") }
            Button { Task { await model.askStop(work) } } label: { Label("I gave up on it", systemImage: "xmark.circle") }
        }
        .padding(.horizontal, K.gutter)
    }

    private func kick(_ pr: RoomsKit.Progress?) -> String {
        if work.kind == .tv, let s = pr?.season, let e = pr?.episode { return "\(work.kind.nowVerb) · S\(s) · E\(e)" }
        if let p = pr?.page, let of = pr?.of { return "\(work.kind.nowVerb) · p. \(p) of \(of)" }
        if let p = pr?.percent { return "\(work.kind.nowVerb) · \(p)% through" }
        return "\(work.kind.nowVerb) · since \(dayMonth(now.startedOn))"
    }

    @ViewBuilder private func action(next: String?, short: String?) -> some View {
        Group {
            if let next, let short {
                Button(ticked ? "✓ \(short)" : "Watched \(short)") {
                    withAnimation(.spring(duration: 0.3)) { ticked = true }
                    Task {
                        await model.watched(work, next: next)
                        try? await Task.sleep(for: .milliseconds(400))
                        ticked = false
                    }
                }
                .disabled(ticked)
            } else if work.kind == .book {
                Button("Update") { model.open(.title(work)) }
            } else {
                Button("Finished") { model.openLog(LogTarget(work: work)) }
            }
        }
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(.white))
        .buttonStyle(.plain)
    }
}

struct HeroNow: View {
    @Environment(AppModel.self) private var model
    var now: Now
    var work: Work
    @State private var ticked = false

    var body: some View {
        let pr = Progress.of(now.at, work: work)
        let next = work.kind == .tv ? pr?.next : nil
        let short = next?.replacingOccurrences(of: #"^S\d+\s*"#, with: "", options: .regularExpression)
        let still = Stills.shared.url(work)
        ZStack(alignment: .bottomLeading) {
            if still != nil {
                Color.clear.frame(maxWidth: .infinity).frame(height: 240)
                    .overlay { WebImage(url: still) { Rectangle().fill(K.raised) } }.clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .init(x: 0.5, y: 0.3), endPoint: .bottom)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .bottom) {
                        words(pr, short: short)
                        Spacer(minLength: 12)
                        action(next: next, short: short)
                    }
                    if let p = pr?.percent { Meter(fraction: Double(p) / 100, colour: K.orange) }
                }
                .padding(16)
            } else {
                // a book, or anything without a wide still: its cover stood up on a blurred,
                // darkened copy of itself, as the Feed does (a cover stretched wide is a mess)
                Color.clear.frame(maxWidth: .infinity).frame(height: 240)
                    .overlay {
                        WebImage(url: work.coverURL) { DrawnCover(work: work) }
                            .scaleEffect(1.6).blur(radius: 30).saturation(1.35).brightness(-0.32)
                    }
                    .clipped()
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        Poster(work: work, width: 98, radius: 4)
                            .shadow(color: .black.opacity(0.55), radius: 14, y: 10)
                            .modifier(Drift(seed: work.id))
                        words(pr, short: short).padding(.top, 2)
                        Spacer(minLength: 0)
                    }
                    HStack(alignment: .center, spacing: 14) {
                        if let p = pr?.percent { Meter(fraction: Double(p) / 100, colour: K.orange) } else { Spacer(minLength: 0) }
                        action(next: next, short: short)
                    }
                }
                .padding(16)
                .frame(height: 240, alignment: .top)
            }
        }
        .task(id: work.id) { await Stills.shared.fetch(work, catalog: model.catalog, demo: model.service.isDemo) }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.open(.title(work)) }
        .padding(.horizontal, K.gutter)
    }

    private func words(_ pr: RoomsKit.Progress?, short: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(kick(pr)).font(K.caption).foregroundStyle(.white.opacity(0.75))
            Text(work.title).font(K.title).foregroundStyle(.white).lineLimit(3).minimumScaleFactor(0.8)
            if let short { Text("Next: \(short)").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8)) }
            else if let c = work.creator?.split(separator: ",").first { Text(String(c)).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8)) }
        }
    }

    private func kick(_ pr: RoomsKit.Progress?) -> String {
        if work.kind == .tv, let s = pr?.season, let e = pr?.episode { return "Season \(s) · episode \(e)" }
        if let p = pr?.page, let of = pr?.of { return "p. \(p) of \(of)" }
        if let p = pr?.percent { return "\(p)% through" }
        return "\(work.kind.nowVerb) · since \(dayMonth(now.startedOn))"
    }

    @ViewBuilder private func action(next: String?, short: String?) -> some View {
        if let next, let short {
            Button {
                withAnimation(.spring(duration: 0.3)) { ticked = true }
                Task {
                    await model.watched(work, next: next)
                    try? await Task.sleep(for: .milliseconds(400))
                    ticked = false
                }
            } label: { Text(ticked ? "✓ Watched \(short)" : "Watched \(short)") }
            .buttonStyle(PillButtonStyle(wide: false))
            .disabled(ticked)
        } else if work.kind == .book {
            Button("Update") { model.open(.title(work)) }.buttonStyle(PillButtonStyle(wide: false))
        } else {
            Button("Finished") { model.openLog(LogTarget(work: work)) }.buttonStyle(PillButtonStyle(wide: false))
        }
    }
}

struct AlsoOnTheGo: View {
    @Environment(AppModel.self) private var model
    var nows: [Now]
    var snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Also on the go")
            VStack(spacing: 0) {
                ForEach(nows, id: \.workId) { n in
                    if let w = n.work ?? snap.work(n.workId) {
                        let pc = Progress.of(n.at, work: w)?.percent
                        Button { model.open(.title(w)) } label: {
                            HomeRow(work: w, sub: n.at ?? "\(w.kind.nowVerb) since \(dayMonth(n.startedOn))", percent: pc)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// a cover, a title and a line under it; a percentage on the right when there is one
struct HomeRow<Trailing: View>: View {
    var work: Work
    var sub: String
    var percent: Int?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Poster(work: work, width: 44, radius: 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
                Text(sub).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                if let percent { Meter(fraction: Double(percent) / 100).frame(maxWidth: 160) }
            }
            Spacer(minLength: 8)
            if let percent {
                (Text("\(percent)").font(.system(size: 20, weight: .bold)) + Text("%").font(K.sub).foregroundColor(K.secondary))
                    .foregroundStyle(K.text).monospacedDigit()
            }
            trailing
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
extension HomeRow where Trailing == EmptyView {
    init(work: Work, sub: String, percent: Int? = nil) { self.work = work; self.sub = sub; self.percent = percent; self.trailing = EmptyView() }
}

// MARK: your people right now

/// everyone you share a room with, whatever they're partway through (homeNowFriends)
struct PeopleNow: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot

    private var nows: [Now] {
        let ids = Set(snap.roomMembers.map(\.userId)).subtracting([snap.me.id])
        let today = Stamp.today()
        var seen = Set<String>()
        return snap.theirNows.filter { n in
            ids.contains(n.userId) && !PartID.isPart(n.workId) && (n.work ?? snap.work(n.workId)) != nil
                && n.recent(today: today) && seen.insert(n.userId + n.workId).inserted
        }
        .prefix(8).map { $0 }
    }

    var body: some View {
        let list = nows
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead(title: "Your people right now") {
                    Text("\(list.count) on the go").font(K.sub).foregroundStyle(K.secondary)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(list, id: \.self) { n in PersonNowCard(now: n, snap: snap) }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

struct PersonNowCard: View {
    @Environment(AppModel.self) private var model
    var now: Now
    var snap: Snapshot
    var inStack = false

    /// "S2 E4", "40%", or what they said
    static func whereAt(_ pr: RoomsKit.Progress?, _ at: String?) -> String? {
        if let s = pr?.season, let e = pr?.episode { return "S\(s) E\(e)" }
        if let p = pr?.percent { return "\(p)%" }
        return at
    }

    var body: some View {
        let w = now.work ?? snap.work(now.workId)
        let pr = Progress.of(now.at, work: w)
        let whereAt = Self.whereAt(pr, now.at)
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                Color.clear.frame(width: 210, height: 118)
                    .overlay { Still(work: w) }.clipped()
                if let p = pr?.percent { Meter(fraction: Double(p) / 100, colour: .white, height: 3).padding(8) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 8) {
                CharacterView(snap.person(now.userId), size: FaceSize.row)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w?.title ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                    Text([snap.person(now.userId)?.handle ?? "someone", whereAt].compactMap { $0 }.joined(separator: " · "))
                        .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                }
            }
        }
        .frame(width: 210, alignment: .leading)
        .contentShape(Rectangle())
        // inside a sheet with its own pages (a room), the page opens there instead
        .onTapGesture { if !inStack, let w { model.open(.title(w)) } }
    }
}

// MARK: Up next

// MARK: For you

/// Recommendations from your people, each saying who and why: the friend whose taste is
/// closest to yours who loved it, how close, what you'd likely give it, the list it's next
/// in, with Up next one tap away (homePicks, paintForYou)
struct ForYou: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    var picks: [Pick]
    var whys: [String: ListWhy]
    var onAdd: (String) -> Void

    var body: some View {
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead(title: "For you") { Text("from your people").font(K.sub).foregroundStyle(K.secondary) }
                VStack(spacing: 0) {
                    ForEach(picks) { p in
                        ForYouRow(pick: p, why: whys[p.work.id], list: whys[p.work.id].flatMap { model.list($0.listId) }, snap: snap) { onAdd(p.work.id) }
                        if p.id != picks.last?.id { Hairline().padding(.leading, K.gutter + 86) }
                    }
                }
            }
        }
    }
}

struct ForYouRow: View {
    @Environment(AppModel.self) private var model
    var pick: Pick
    var why: ListWhy?
    var list: ListCard?
    var snap: Snapshot
    var onAdd: () -> Void
    @State private var adding = false

    var body: some View {
        let w = pick.work
        let inUp = snap.inUpNext(w.id)
        HStack(alignment: .top, spacing: 16) {
            Poster(work: w, width: 70, radius: 7)
                .onTapGesture { model.open(.title(w)) }
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.title).font(K.row).foregroundStyle(K.text).lineLimit(2)
                    Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · ")).font(K.sub).foregroundStyle(K.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.open(.title(w)) }
                who
                if let why { ListReason(list: list, text: why.text, snap: snap) }
                Text("You'd likely give it \(pick.likely)").font(.system(size: 14, weight: .semibold)).foregroundStyle(K.likely)
                Button {
                    adding = true
                    onAdd()
                    Task { await model.setUpNext(w, on: true, quiet: true); adding = false }
                } label: {
                    Text(inUp ? "In Up next ✓" : "+ Up next").contentTransition(.numericText())
                }
                .buttonStyle(UpNextChipStyle(on: inUp))
                .disabled(inUp || adding)
                .padding(.top, 2)
                .animation(.spring(duration: 0.3), value: inUp)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 14)
    }

    @ViewBuilder private var who: some View {
        if let c = pick.closest(me: snap.me.id) {
            let others = pick.others(me: snap.me.id)
            HStack(spacing: 7) {
                CharacterView(snap.person(c.id), size: FaceSize.small)
                (Text(snap.person(c.id)?.handle ?? "someone").bold() + Text(" loved it")
                 + Text(others > 0 ? " +\(others)" : "").foregroundColor(K.secondary)
                 + Text(c.match.map { $0 >= 55 ? " · \($0)% match" : "" } ?? ""))
                    .font(.system(size: 14)).foregroundStyle(K.text).lineLimit(1)
            }
        }
    }
}

/// "Next in Cities at night · you've seen 3 of 5", with the list's maker
struct ListReason: View {
    var list: ListCard?
    var text: String
    var snap: Snapshot
    var body: some View {
        HStack(spacing: 7) {
            if let list, !list.curated, list.owner != snap.me.id { CharacterView(snap.person(list.owner), size: FaceSize.small) }
            else { Image(systemName: "list.bullet").font(.system(size: 11, weight: .bold)).foregroundStyle(K.secondary).frame(width: 22) }
            Text(text).font(.system(size: 14)).foregroundStyle(K.secondary).lineLimit(2)
        }
    }
}

struct UpNextChipStyle: ButtonStyle {
    var on: Bool
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 14, weight: .semibold))
            .foregroundStyle(on ? K.secondary : .black)
            .padding(.horizontal, 14).frame(height: 32)
            .background(Capsule().fill(on ? K.raised : .white))
            .opacity(c.isPressed ? 0.6 : 1)
    }
}

/// Popular this week, beyond your people: what's trending in films, shows, books and games,
/// less what you've logged or are on (homePop in index.html)
struct PopularRow: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    /// what Home already shows further up, or that's on your Up next
    var without: Set<String> = []

    var body: some View {
        let soon = Set(model.soon.map(\.id))
        let list = model.popular.filter { !snap.logged($0.id) && snap.myNow($0.id) == nil && !soon.contains($0.id) && !without.contains($0.id) }.prefix(10)
        VStack(alignment: .leading, spacing: 12) {
            if !list.isEmpty {
                SectionHead(title: "Popular this week") {
                    Text("beyond your people").font(K.sub).foregroundStyle(K.secondary)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(Array(list)) { w in
                            Button { model.open(.title(w)) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Poster(work: w, width: 112)
                                    Text(w.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                                    Text(label(w)).font(.system(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
                                }
                                .frame(width: 112, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
        }
        .task { await model.loadPopular() }
    }

    private func label(_ w: Work) -> String {
        if w.kind == .game, let r = w.release, r > Stamp.today() { return "Game · out " + Said.ahead(r) }
        return w.kind.label
    }
}
