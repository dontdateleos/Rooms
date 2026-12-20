import SwiftUI
import RoomsKit

/// A title's page (openWork in index.html): the still, what it is, the actions, your log,
/// the numbers, your people (kept back until you've rated it, so they don't sway you), what
/// you're up to, episodes, where to watch, its series, the lists it's in, more like it.
struct TitlePage: View {
    @Environment(AppModel.self) private var model
    var hit: Work

    @State private var work: Work?
    @State private var entries: [Entry] = []
    @State private var watch: WatchOptions?
    @State private var like: [Work] = []
    @State private var series: Series?
    @State private var aboutOpen = false
    @State private var scrolled = false
    @State private var sheet: TitleSheet?

    private var w: Work { work ?? model.snapshot?.work(hit.id) ?? hit }

    var body: some View {
        let snap = model.snapshot
        let mine = snap?.myEntry(w.id)
        let theirs = latestPerPerson(entries.filter { $0.userId != snap?.me.id })
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .background(GeometryReader { g in
                        Color.clear.preference(key: ScrollKey.self, value: g.frame(in: .named("page")).maxY)
                    })
                VStack(alignment: .leading, spacing: 26) {
                    actions(mine: mine)
                    if let mine { YourLog(entry: mine, work: w) }
                    Numbers(mine: mine, theirs: theirs, work: w)
                    if mine != nil { PeopleSay(entries: theirs) }
                    if let now = snap?.myNow(w.id) { WatchingCard(work: w, now: now) }
                    if !theirs.isEmpty || !watchingNow.isEmpty { People(entries: theirs, watching: watchingNow, rated: mine != nil, work: w) }
                    if w.kind == .tv && !w.isPart { Episodes(show: w) }
                    if let watch, !(watch.included.isEmpty && watch.paid.isEmpty) { WhereToWatch(options: watch) }
                    if let series { SeriesRow(series: series, current: w.id) }
                    InLists(workId: w.id)
                    if !like.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHead("More like this")
                            LinkedPosterRow(works: like)
                        }
                    }
                    Details(work: w)
                }
                .padding(.top, 20)
                .padding(.bottom, 50)
            }
        }
        .coordinateSpace(name: "page")
        .onPreferenceChange(ScrollKey.self) { y in
            let s = y < 90
            if s != scrolled { withAnimation(.easeOut(duration: 0.18)) { scrolled = s } }
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { if scrolled { SlimBar(work: w, mine: mine) } }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6).opacity(scrolled ? 0 : 1) }
        .task(id: hit.id) { await fill() }
        .sheet(item: $sheet) { t in
            switch t {
            case .addRun: AddToRunSheet(work: w)
            case .tell: TellSheet(work: w)
            case .share:
                if let mine = model.snapshot?.myEntry(w.id) { SharePictureSheet(what: .log(mine, w)) }
            }
        }
        .task {
            guard let t = model.titleOpen else { return }
            model.titleOpen = nil
            try? await Task.sleep(for: .seconds(1))
            sheet = t
        }
    }

    /// whoever you share things with who's on it now
    private var watchingNow: [Now] { (model.snapshot?.theirNows ?? []).filter { $0.workId == w.id } }

    private func fill() async {
        let c = model.catalog, svc = model.service, hit = hit
        async let full = c.detail(hit)
        async let es = Self.entries(svc, hit.id)
        async let wt = c.watch(hit, region: Locale.current.region?.identifier ?? "AU")
        async let sim = c.similar(hit)
        async let ser = c.series(hit)
        work = await full
        entries = await es
        watch = await wt
        like = await sim
        series = await ser
    }

    private static func entries(_ svc: RoomsService, _ id: String) async -> [Entry] {
        (try? await svc.entries(forWork: id)) ?? []
    }

    // MARK: the top

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 250)
                    .overlay { Still(work: w) }.clipped()
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, K.ground], startPoint: .top, endPoint: .bottom)
            }
            HStack(alignment: .bottom, spacing: 16) {
                Poster(work: w, width: 104)
                    .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
                VStack(alignment: .leading, spacing: 5) {
                    Text(w.title).font(K.title).foregroundStyle(K.text).lineLimit(3).minimumScaleFactor(0.8)
                    if let c = w.creator?.components(separatedBy: ", ").first, !c.isEmpty, !w.isPart {
                        NavigationLink(value: CreatorRef(name: c, kind: w.kind)) {
                            Text(subline(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Everything else by \(c)")
                    } else {
                        Text(subline(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(2)
                    }
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, K.gutter)
            .padding(.top, -64)
            if !w.genres.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(w.genres.prefix(4), id: \.self) { g in
                            Text(g).font(.system(size: 12, weight: .semibold)).foregroundStyle(K.secondary)
                                .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(K.card))
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
                .padding(.top, 14)
            }
            if let about = w.overview, !about.isEmpty {
                Text(about).font(.system(size: 15)).foregroundStyle(K.text.opacity(0.85))
                    .lineLimit(aboutOpen ? nil : 3)
                    .padding(.horizontal, K.gutter).padding(.top, 14)
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { aboutOpen.toggle() } }
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func actions(mine: Entry?) -> some View {
        let snap = model.snapshot
        let queued = snap?.inUpNext(w.id) == true
        let on = snap?.myNow(w.id) != nil
        return HStack(spacing: 10) {
            Button { model.logging = LogTarget(work: w, edit: nil) } label: {
                Text(mine == nil ? "\(w.kind.verb) it" : "Log again").lineLimit(1).minimumScaleFactor(0.8)
            }
            .buttonStyle(PillButtonStyle())
            // a pill of its own that says what it does (the owner's pick, B): "Start watching",
            // then "Watching" in orange; tapped again it asks before putting it down
            if on {
                Menu {
                    Button { Task { await model.stopNow(w) } } label: { Label("Put it down", systemImage: "stop") }
                } label: {
                    HStack(spacing: 7) {
                        Circle().fill(K.orange).frame(width: 9, height: 9)
                        Text(w.kind.nowVerb).foregroundStyle(K.orange)
                    }
                    .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(K.raised))
                }
                .accessibilityLabel("\(w.kind.nowVerb), tap to put it down")
            } else {
                Button { Task { await model.startNow(w) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.system(size: 13, weight: .bold))
                        Text("Start " + w.kind.verbTo + "ing").lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .buttonStyle(GreyPillButtonStyle())
            }
            // tell someone to watch it: orange, because it's the one that reaches your people
            Button { Haptics.tap(); sheet = .tell } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 50, height: 50).background(Circle().fill(K.orange))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tell someone to \(w.kind.verbTo) it")
            Menu {
                if let mine {
                    Button { model.logging = LogTarget(work: w, edit: mine) } label: { Label("Change your log", systemImage: "pencil") }
                    Button { sheet = .share } label: { Label("Share as a picture", systemImage: "square.and.arrow.up") }
                }
                if queued {
                    Button { Task { await model.setUpNext(w, on: false) } } label: { Label("Take out of Up next", systemImage: "bookmark.slash") }
                } else {
                    Button { Task { await model.setUpNext(w, on: true) } } label: {
                        Label(mine == nil ? "Add to Up next" : "Back on Up next", systemImage: "bookmark")
                    }
                }
                Button { sheet = .addRun } label: { Label("Add to a run", systemImage: "square.stack") }
                if let link = DeepLink.link(work: w, by: model.me?.handle) {
                    ShareLink(item: link, message: Text("\(w.title), on Print Run")) { Label("Send a link", systemImage: "link") }
                }
                Button { sheet = .tell } label: { Label("Tell someone", systemImage: "paperplane") }
                if on {
                    Button { Task { await model.stopNow(w) } } label: { Label("Put it down", systemImage: "stop") }
                }
                if let mine {
                    Button(role: .destructive) { Task { await model.deleteLog(mine) } } label: { Label("Delete your log", systemImage: "trash") }
                }
            } label: {
                RoundActionLabel(symbol: queued ? "bookmark.fill" : "ellipsis", label: queued ? "In Up next, more" : "More", on: queued)
            }
        }
        .padding(.horizontal, K.gutter)
    }
}

/// "Watched it" sits beside these: Up next, Watching, More
struct RoundAction: View {
    var symbol: String
    var label: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) { RoundActionLabel(symbol: symbol, label: label, on: on) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RoundActionLabel: View {
    var symbol: String
    var label: String
    var on: Bool
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(on ? K.orange : K.text)
            .frame(width: 50, height: 50)
            .background(Circle().fill(K.raised))
            .accessibilityLabel(label)
    }
}

struct BackButton: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 36, height: 36).background(Circle().fill(.black.opacity(0.45)))
        }
        .accessibilityLabel("Close")
    }
}

/// once you've scrolled past the poster: the title and the one action, small
struct SlimBar: View {
    @Environment(AppModel.self) private var model
    var work: Work
    var mine: Entry?
    var body: some View {
        HStack(spacing: 12) {
            BackButton()
            Poster(work: work, width: 26, radius: 4)
            Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(1)
            Spacer()
            if let mine {
                // your old stars: tap them to rate it again
                Button { model.logging = LogTarget(work: work, edit: mine) } label: { ScoreText(score: mine.score, size: 15) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Change your rating")
            } else {
                Button("\(work.kind.verb) it") { model.logging = LogTarget(work: work, edit: nil) }
                    .buttonStyle(PillButtonStyle(wide: false)).controlSize(.small)
                    .scaleEffect(0.8)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 6)
        .background(.ultraThinMaterial)
        .background(K.ground.opacity(0.7))
        .overlay(alignment: .bottom) { Hairline() }
        .transition(.opacity)
    }
}

private struct ScrollKey: PreferenceKey {
    static let defaultValue: CGFloat = 1000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// each person's latest
func latestPerPerson(_ es: [Entry]) -> [Entry] {
    var best: [String: Entry] = [:]
    for e in es where best[e.userId] == nil || (best[e.userId]!.ratedOn, best[e.userId]!.createdAt ?? "") < (e.ratedOn, e.createdAt ?? "") { best[e.userId] = e }
    return best.values.sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
}

// MARK: your log

struct YourLog: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    var work: Work
    @State private var shown = false

    var body: some View {
        Button { model.logging = LogTarget(work: work, edit: entry) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    CharacterView(model.me, size: FaceSize.row)
                    Text("You").font(K.row).foregroundStyle(K.text)
                    ScoreText(score: entry.score, size: 16, colour: K.orange)
                    Spacer()
                    Text(Said.day(entry.ratedOn)).font(K.sub).foregroundStyle(K.tertiary)
                }
                if let note = entry.note, !note.isEmpty { NoteText(note: note, shown: $shown) }
                if let loved = entry.loved, !loved.isEmpty {
                    Text(loved.map { $0.hasPrefix("person:") ? String($0.dropFirst(7)) : $0 }.joined(separator: " · "))
                        .font(K.sub).foregroundStyle(K.secondary)
                }
            }
            .card()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, K.gutter)
        .accessibilityHint("Change your log")
    }
}

/// a note with its spoilers hidden until tapped
struct NoteText: View {
    var note: String
    @Binding var shown: Bool
    var font: Font = .system(size: 15)
    var body: some View {
        let runs = Spoiler.runs(note)
        runs.reduce(Text("")) { t, r in
            t + (r.1 && !shown ? Text(String(repeating: "▇", count: max(3, min(r.0.count, 24)))).foregroundColor(K.raised)
                               : Text(r.0).foregroundColor(K.text.opacity(0.9)))
        }
        .font(font)
        // only a note with a spoiler takes the tap, so tapping a plain note still opens your log
        .modifier(Poke(on: Spoiler.hasOne(note)) { withAnimation { shown.toggle() } })
        .accessibilityLabel(shown || !Spoiler.hasOne(note) ? Spoiler.plain(note) : "Has a spoiler. Tap to show.")
    }
}

// MARK: the numbers

/// you · your people · logged it · agree. Your people's two stay hushed until you rate it.
struct Numbers: View {
    @Environment(AppModel.self) private var model
    var mine: Entry?
    var theirs: [Entry]
    var work: Work

    var body: some View {
        let scores = theirs.map(\.score)
        let agree = Agreement.of(scores + (mine.map { [$0.score] } ?? []))
        HStack(spacing: 0) {
            // your stars open the log sheet: to rate it again, or for the first time
            Button { Haptics.tap(); model.logging = LogTarget(work: work, edit: mine) } label: {
                cell(mine.map { Score.label($0.score) } ?? "–", "You", hushed: false)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(mine == nil ? "Rate it" : "Change your rating")
            divider
            cell(Agreement.average(theirs).map { $0 + "★" } ?? "–", "Your people", hushed: mine == nil && !theirs.isEmpty)
            divider
            cell("\(theirs.count)", "Logged it", hushed: false)
            divider
            cell(agree.map { "\($0)%" } ?? "–", "Agree", hushed: mine == nil && agree != nil)
        }
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
        .padding(.horizontal, K.gutter)
    }

    private var divider: some View { Rectangle().fill(K.hairlineStrong).frame(width: 0.5, height: 30) }

    private func cell(_ value: String, _ label: String, hushed: Bool) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 19, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                .blur(radius: hushed ? 7 : 0)
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(K.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hushed ? "\(label): after you rate it" : "\(label): \(value)")
    }
}

// MARK: what you're on

/// what you're up to on it: next episode, the page, or just where you said
struct WatchingCard: View {
    @Environment(AppModel.self) private var model
    var work: Work
    var now: Now
    @State private var page: Double = 0
    @State private var at = ""

    var body: some View {
        let p = Progress.of(now.at, work: work)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(work.kind.nowVerb.uppercased()).font(K.caption).tracking(0.6).foregroundStyle(K.orange)
                Spacer()
                Text(sinceLine).font(K.sub).foregroundStyle(K.secondary)
            }
            if work.kind == .tv, let next = p?.next {
                HStack {
                    Text(now.at ?? "").font(.system(size: 22, weight: .bold)).foregroundStyle(K.text)
                    Spacer()
                    Button("Watched E\((p?.episode ?? 0) + 1)") {
                        Task { await model.startNow(work, at: next) }
                    }
                    .buttonStyle(PillButtonStyle(wide: false))
                }
            } else if work.kind == .book, let len = work.length, len > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("p. \(Int(page)) of \(len)").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(K.text)
                    Slider(value: $page, in: 0...Double(len), step: 1, onEditingChanged: { editing in
                        if !editing { Task { await model.startNow(work, at: "p. \(Int(page)) of \(len)") } }
                    })
                    .tint(K.orange)
                }
                .onAppear { page = Double(p?.page ?? 0) }
            } else {
                TextField("", text: $at, prompt: Text(work.kind.stopHint).foregroundStyle(K.tertiary))
                    .keynoteField()
                    .submitLabel(.done)
                    .onSubmit { Task { await model.startNow(work, at: at.trimmingCharacters(in: .whitespaces).isEmpty ? nil : at) } }
                    .onAppear { at = now.at ?? "" }
            }
            if let pct = p?.percent {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(K.raised)
                        Capsule().fill(K.orange).frame(width: max(6, g.size.width * CGFloat(pct) / 100))
                    }
                }
                .frame(height: 4)
            }
            HStack {
                Button("Finished it") { model.logging = LogTarget(work: work, edit: nil) }.buttonStyle(.quiet)
                Spacer()
                Button("Put it down") { Task { await model.stopNow(work) } }.buttonStyle(.quiet)
            }
        }
        .card()
        .padding(.horizontal, K.gutter)
    }

    /// nowLine in index.html, when no place is given
    private var sinceLine: String {
        guard let d = Stamp.date(now.startedOn) else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: Date())).day ?? 0
        if days <= 0 { return "started today" }
        if days == 1 { return "since yesterday" }
        if days < 14 { return "\(days) days in" }
        return "since " + d.formatted(.dateTime.month(.abbreviated).day())
    }
}

// MARK: your people

struct People: View {
    var entries: [Entry]
    var watching: [Now]
    var rated: Bool
    var work: Work

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Your people")
            VStack(spacing: 0) {
                ForEach(watching, id: \.userId) { n in
                    PersonNowRow(now: n, work: work)
                    Hairline().padding(.leading, 58)
                }
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(entries) { e in
                            TheirRow(entry: e)
                            if e.id != entries.last?.id { Hairline().padding(.leading, 58) }
                        }
                    }
                    .blur(radius: rated ? 0 : 9)
                    .allowsHitTesting(rated)
                    if !rated && !entries.isEmpty {
                        VStack(spacing: 4) {
                            Text("\(entries.count) of your people logged it").font(K.row).foregroundStyle(K.text)
                            Text("Rate it to see what they gave it").font(K.sub).foregroundStyle(K.secondary)
                        }
                        .padding(.vertical, 10).padding(.horizontal, 18)
                        .background(Capsule().fill(.black.opacity(0.55)))
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
            .clipShape(RoundedRectangle(cornerRadius: K.radius, style: .continuous))
            .padding(.horizontal, K.gutter)
        }
    }
}

private struct PersonNowRow: View {
    @Environment(AppModel.self) private var model
    var now: Now
    var work: Work
    var body: some View {
        let who = model.snapshot?.person(now.userId)
        HStack(spacing: 12) {
            CharacterView(who, size: FaceSize.row)
            VStack(alignment: .leading, spacing: 2) {
                Text(who?.handle ?? "").font(K.row).foregroundStyle(K.text)
                Text("\(work.kind.nowVerb) · \(now.at ?? "just started")").font(K.sub).foregroundStyle(K.orange)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

private struct TheirRow: View {
    @Environment(AppModel.self) private var model
    var entry: Entry
    @State private var shown = false
    var body: some View {
        let who = entry.profile ?? model.snapshot?.person(entry.userId)
        HStack(alignment: .top, spacing: 12) {
            CharacterView(who, size: FaceSize.row)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(who?.handle ?? "").font(K.row).foregroundStyle(K.text)
                    ScoreText(score: entry.score, size: 15)
                    Spacer()
                    Text(Said.ago(entry.createdAt)).font(K.sub).foregroundStyle(K.tertiary)
                }
                if let n = entry.note, !n.isEmpty { NoteText(note: n, shown: $shown).lineLimit(4) }
                if let l = entry.loved, !l.isEmpty {
                    Wrap(spacing: 6) { ForEach(l, id: \.self) { k in SayTag(key: k) } }.padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

/// what your people's bubbles add up to, most said first: why they liked it, not just how
/// much (once you've rated it, like their scores)
struct PeopleSay: View {
    var entries: [Entry]
    var body: some View {
        let t = Reasons.tally(entries)
        if !t.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Your people say")
                Wrap(spacing: 8) {
                    ForEach(t.prefix(8), id: \.key) { item in SayTag(key: item.key, n: item.n, big: true) }
                }
                .padding(.horizontal, K.gutter)
            }
        }
    }
}

/// one reason someone picked (a person who made it in orange), with how many said it
struct SayTag: View {
    var key: String
    var n = 1
    var big = false
    var body: some View {
        let person = key.hasPrefix("person:")
        let word = person ? String(key.dropFirst(7)) : key
        (Text(word) + (n > 1 ? Text("  ×\(n)").foregroundColor(K.secondary) : Text("")))
            .font(.system(size: big ? 14 : 12, weight: .semibold))
            .foregroundStyle(person ? K.orange : K.text)
            .padding(.horizontal, big ? 13 : 9).frame(height: big ? 32 : 24)
            .background(Capsule().fill(person ? K.orange.opacity(0.16) : (big ? K.card : K.raised)))
    }
}

// MARK: episodes

/// a show's seasons as pills, each season's episodes below: tap to tick, hold to rate
struct Episodes: View {
    @Environment(AppModel.self) private var model
    var show: Work
    @State private var seasons: [Work] = []
    @State private var picked: String?
    @State private var eps: [Work] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !seasons.isEmpty {
                SectionHead("Episodes")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(seasons) { s in
                            Chip(text: "Season \(PartID(s.id)?.season ?? 0)", on: picked == s.id) { picked = s.id }
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
                VStack(spacing: 0) {
                    ForEach(eps) { e in
                        EpisodeRow(ep: e, season: seasons.first { $0.id == picked }, show: show)
                        if e.id != eps.last?.id { Hairline().padding(.leading, 60) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
                .padding(.horizontal, K.gutter)
                Text("Tap to tick one off. Hold to rate it.").font(K.sub).foregroundStyle(K.tertiary).padding(.horizontal, K.gutter)
            }
        }
        .task(id: show.id) {
            seasons = await model.catalog.seasons(showId: show.id)
            // the season you're up to, else the first
            let at = Progress.of(model.snapshot?.myNow(show.id)?.at, work: show)?.season
            picked = seasons.first { PartID($0.id)?.season == at }?.id ?? seasons.first?.id
        }
        .task(id: picked) {
            guard let picked else { eps = []; return }
            eps = await model.catalog.episodes(seasonId: picked)
        }
    }
}

private struct EpisodeRow: View {
    @Environment(AppModel.self) private var model
    var ep: Work
    var season: Work?
    var show: Work
    var body: some View {
        let on = model.snapshot?.seen.contains(ep.id) == true
        let mine = model.snapshot?.myEntry(ep.id)
        HStack(spacing: 14) {
            Image(systemName: on || mine != nil ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24)).foregroundStyle(on || mine != nil ? K.orange : K.tertiary)
            VStack(alignment: .leading, spacing: 2) {
                Text("E\(PartID(ep.id)?.episode ?? 0) · \(ep.title)").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                if let l = ep.length, l > 0 { Text("\(l) min").font(K.sub).foregroundStyle(K.secondary) }
            }
            Spacer()
            if let mine { ScoreText(score: mine.score, size: 14, colour: K.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { Task { await model.tick(ep, season: season, show: show, on: !on) } }
        .onLongPressGesture {
            Haptics.tap()
            model.logging = LogTarget(work: ep, edit: mine, parents: [show] + (season.map { [$0] } ?? []))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Rate it") { model.logging = LogTarget(work: ep, edit: mine, parents: [show] + (season.map { [$0] } ?? [])) }
    }
}

// MARK: where to watch, series, lists, more like this, details

struct WhereToWatch: View {
    var options: WatchOptions
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Where to watch")
            VStack(alignment: .leading, spacing: 12) {
                if !options.included.isEmpty { line("With a subscription", options.included) }
                if !options.paid.isEmpty { line("Rent or buy", options.paid) }
            }
            .card()
            .padding(.horizontal, K.gutter)
        }
    }

    private func line(_ label: String, _ services: [WatchOptions.Service]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(K.sub).foregroundStyle(K.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(services, id: \.self) { s in
                        HStack(spacing: 6) {
                            if let logo = s.logo {
                                WebImage(url: logo) { K.raised }.frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text)
                        }
                        .padding(.horizontal, 10).frame(height: 34).background(Capsule().fill(K.raised))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

struct SeriesRow: View {
    @Environment(AppModel.self) private var model
    var series: Series
    var current: String

    private func work(of p: Series.Part, at i: Int) -> Work {
        if let id = p.id, let known = model.snapshot?.work(id) { return known }
        let kind = Kind(rawValue: String((p.id ?? "book").prefix { $0 != ":" })) ?? .book
        return Work(id: p.id ?? "x:\(i)", kind: kind, title: p.title, year: p.year, cover: p.cover)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: series.name) { Text("\(series.parts.count)").font(K.sub).foregroundStyle(K.secondary) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(series.parts.enumerated()), id: \.offset) { i, p in
                        let w = work(of: p, at: i)
                        let tile = VStack(alignment: .leading, spacing: 5) {
                            Poster(work: w, width: 86)
                                .overlay(RoundedRectangle(cornerRadius: K.posterRadius).strokeBorder(p.id == current ? K.orange : .clear, lineWidth: 2))
                            Text("\(i + 1). \(p.title)").font(.system(size: 12, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                            if let s = model.snapshot?.myEntry(w.id) { ScoreText(score: s.score, size: 12, colour: K.secondary) }
                        }
                        .frame(width: 86)
                        if let id = p.id, id != current { NavigationLink(value: w) { tile }.buttonStyle(.plain) } else { tile }
                    }
                }
                .padding(.horizontal, K.gutter)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// the lists you can see that have it in
/// which lists it's on, your people's first, then yours, then the most liked (paintInLists)
struct InLists: View {
    @Environment(AppModel.self) private var model
    var workId: String
    var body: some View {
        if let snap = model.snapshot {
            let friends = snap.friendIds
            let lists = Array(model.listPool.filter { $0.workIds.contains(workId) }
                .sorted { a, b in
                    let fa = friends.contains(a.owner), fb = friends.contains(b.owner)
                    if fa != fb { return fa }
                    let ma = a.owner == snap.me.id, mb = b.owner == snap.me.id
                    if ma != mb { return ma }
                    return a.likes.count > b.likes.count
                }
                .prefix(4))
            if !lists.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    let ppl = lists.filter { friends.contains($0.owner) }.count
                    SectionHead(title: "In runs") { if ppl > 0 { Text("\(ppl) from your people").font(K.sub).foregroundStyle(K.secondary) } }
                    VStack(spacing: 0) {
                        ForEach(lists) { l in
                            NavigationLink(value: ListRef(id: l.id)) { InListRow(list: l, snap: snap) }.buttonStyle(.plain)
                            if l.id != lists.last?.id { Hairline().padding(.leading, K.gutter + 100) }
                        }
                    }
                }
            }
        }
    }
}

private struct InListRow: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var snap: Snapshot
    var body: some View {
        let n = list.items.count, seen = list.seen(snap)
        HStack(spacing: 16) {
            ListFan(list: list, width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title).font(K.row).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                Text("\(list.by(snap)) · \(seen > 0 ? "seen \(seen) of \(n)" : "\(n) \(n == 1 ? "thing" : "things")")")
                    .font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// a row of posters that open their pages
struct LinkedPosterRow: View {
    @Environment(AppModel.self) private var model
    var works: [Work]
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(works) { w in
                    NavigationLink(value: w) {
                        VStack(alignment: .leading, spacing: 5) {
                            Poster(work: w, width: 96)
                            Text(w.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                            if let s = model.snapshot?.myEntry(w.id) { ScoreText(score: s.score, size: 12, colour: K.secondary) }
                            else if let y = w.year { Text(y).font(.system(size: 12)).foregroundStyle(K.secondary) }
                        }
                        .frame(width: 96)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, K.gutter)
        }
        .scrollIndicators(.hidden)
    }
}

struct Details: View {
    var work: Work

    static func rows(_ work: Work) -> [(String, String)] {
        let c = work.credits
        func credit(_ k: String) -> String { c?[k]?.string ?? "" }
        var out: [(String, String)] = []
        out.append((work.kind.creatorLabel, work.creator ?? ""))
        let writer = work.kind == .book ? "" : credit("writer")
        if writer != work.creator { out.append(("Written by", writer)) }
        out.append(("Shot by", credit("dp")))
        out.append(("Music", credit("composer")))
        out.append(("With", credit("cast")))
        if work.kind != .game { out.append(("Studio", credit("studio"))) }
        if let l = work.length, l > 0 { out.append(("Length", "\(l) \(work.kind.unit)")) }
        if let d = Stamp.date(work.release) { out.append(("Out", d.formatted(.dateTime.day().month(.wide).year()))) }
        return out.filter { !$0.1.isEmpty }
    }
    var body: some View {
        let rows = Self.rows(work)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Details")
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.0) { r in
                        HStack(alignment: .firstTextBaseline) {
                            Text(r.0).font(K.sub).foregroundStyle(K.secondary).frame(width: 96, alignment: .leading)
                            if r.0 == work.kind.creatorLabel {
                                // who made it: each name opens everything else they made
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(r.1.components(separatedBy: ", "), id: \.self) { name in
                                        NavigationLink(value: CreatorRef(name: name, kind: work.kind)) {
                                            HStack(spacing: 4) {
                                                Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(K.text)
                                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(K.tertiary)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            } else {
                                Text(r.1).font(.system(size: 15)).foregroundStyle(K.text)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .card()
                .padding(.horizontal, K.gutter)
            }
        }
    }
}
