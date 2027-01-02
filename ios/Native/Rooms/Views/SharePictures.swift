import SwiftUI
import RoomsKit

/// Share as a picture: a log, your week, or a room's year as a 9:16 card for Stories,
/// Messages or anywhere. A log comes in two looks, poster on orange or still on black; week
/// and year follow the still's quieter look.
enum ShareWhat: Identifiable {
    case log(Entry, Work)
    case week
    /// a room's best of a year, the year settled when it's opened so midnight can't change it
    case roomYear(Room, String)
    case page
    /// your best that came out in a year
    case best(YearRef)
    var id: String {
        switch self {
        case .page: "page"
        case .best(let y): "best\(y.kind.rawValue)\(y.year)"
        case .log(let e, _): "log" + e.id
        case .week: "week"
        case .roomYear(let r, let y): "year" + r.id + y
        }
    }
}

enum ShareLook: String, CaseIterable { case poster = "Poster", still = "Still" }

extension View {
    /// the share picture's sheet, from wherever it's asked for
    func sharePicture(_ what: Binding<ShareWhat?>) -> some View {
        sheet(item: what) { SharePictureSheet(what: $0) }
    }
}

struct SharePictureSheet: View {
    @Environment(AppModel.self) private var model
    var what: ShareWhat
    @AppStorage("shareLook") private var look: ShareLook = .poster
    @State private var ready = false
    @State private var sending: ShareImage?

    var body: some View {
        VStack(spacing: 18) {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(K.text).padding(.top, 24)
            if case .log = what {
                Picker("Look", selection: $look) {
                    ForEach(ShareLook.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 60)
            }
            GeometryReader { g in
                let k = min(g.size.width / 360, g.size.height / 640)
                card
                    .scaleEffect(k)
                    .frame(width: 360 * k, height: 640 * k)
                    .clipShape(RoundedRectangle(cornerRadius: 22 * k, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(ready ? 1 : 0.4)
            }
            Button {
                guard let img = renderShare(card, model: model) else { Haptics.nope(); return }
                Haptics.tap()
                sending = ShareImage(image: img)
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PillButtonStyle())
            .disabled(!ready)
            .padding(.horizontal, K.gutter).padding(.bottom, 12)
        }
        .background(K.ground)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).night()
        .sheet(item: $sending) { ActivitySheet(items: [$0.image]).presentationDetents([.medium, .large]) }
        // every picture on the card is fetched first, so the drawn copy has them all
        .task {
            let want = urls
            await withTaskGroup(of: Void.self) { g in
                // a picture that won't come doesn't hold the button up for good
                g.addTask {
                    await withTaskGroup(of: Void.self) { all in for u in want { all.addTask { _ = await ImageStore.shared.image(u) } } }
                }
                g.addTask { try? await Task.sleep(for: .seconds(6)) }
                await g.next()
                g.cancelAll()
            }
            ready = true
        }
    }

    private var title: String {
        switch what {
        case .log: "Share your log"
        case .week: "Share your week"
        case .roomYear(let r, _): "Share \(r.name)'s year"
        case .page: "Share your page"
        case .best(let y): "Share your \(y.year)"
        }
    }

    private var works: [Work] {
        guard let s = model.snapshot else { return [] }
        switch what {
        case .log(_, let w): return [w]
        case .week: return (ShareCards.week(s, today: Stamp.today())?.entries ?? []).compactMap { $0.work ?? s.work($0.workId) }
        case .roomYear(let r, let y): return ShareCards.roomYear(s, roomId: r.id, year: y).compactMap { s.work($0.workId) }
        case .page: return []
        case .best(let y): return ByYear.best(s, kind: y.kind, year: y.year, shared: true).prefix(5).compactMap { s.work($0) }
        }
    }

    private var urls: [URL] {
        works.flatMap { w in [w.coverURL, Stills.shared.url(w) ?? w.backdropURL].compactMap { $0 } }
    }

    @ViewBuilder private var card: some View {
        if let s = model.snapshot {
            switch what {
            case .log(let e, let w): LogCard(entry: e, work: w, who: e.profile ?? s.person(e.userId), look: look)
            case .week:
                if let wk = ShareCards.week(s, today: Stamp.today()) { WeekCard(week: wk, who: s.me, snap: s) }
                else { Text("Nothing logged this week yet").foregroundStyle(K.secondary).frame(width: 360, height: 640).background(.black) }
            case .roomYear(let r, let y):
                RoomYearCard(room: r, picks: ShareCards.roomYear(s, roomId: r.id, year: y), year: y, snap: s)
            case .page: PageCard(snap: s)
            case .best(let y): BestYearCard(ref: y, snap: s)
            }
        }
    }
}

/// your page as a picture: on the paper, as the site prints it. Your head in your ink, your
/// numbers, and the people you log with overlapping underneath
struct PageCard: View {
    var snap: Snapshot
    private let ink = Color(hex: 0x0D0D0D)
    var body: some View {
        let year = String(Stamp.today().prefix(4))
        let people = Array(Set(snap.roomMembers.map(\.userId)).subtracting([snap.me.id]).sorted().prefix(4))
        let runs = snap.themeLists.filter { $0.owner == snap.me.id }.count
        VStack(spacing: 0) {
            Spacer(minLength: 30)
            CharacterView(snap.me, size: 150)
            Text(snap.me.handle).font(.system(size: 46, weight: .black)).tracking(-1.5).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 10)
            Text("on Print Run").font(.system(size: 15, weight: .medium)).foregroundStyle(ink.opacity(0.6))
            HStack(spacing: 30) {
                stat("\(snap.mine.count)", "logged")
                // the same count as the Journal: what you put down isn't in it
                stat("\(Library.bars(snap, year: year, kind: nil).total)", "this year")
                stat("\(runs)", runs == 1 ? "run" : "runs")
            }
            .padding(.top, 26)
            if !people.isEmpty {
                FaceStack(people: people.map { snap.person($0) }, size: 56).padding(.top, 34)
                Text("and the people I log with").font(.system(size: 14, weight: .semibold)).foregroundStyle(ink.opacity(0.7)).padding(.top, 8)
            }
            Spacer(minLength: 20)
            (Text("PRINT RUN ") + Text("1/1").foregroundColor(K.orange))
                .font(.system(size: 14, weight: .heavy)).tracking(0.6).foregroundStyle(ink)
        }
        .padding(26)
        .frame(width: 360, height: 640)
        .background(Inks.paper)
        .environment(\.facesOnPaper, true)
        .environment(\.colorScheme, .light)
    }

    private func stat(_ n: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.system(size: 26, weight: .heavy)).monospacedDigit().foregroundStyle(ink)
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.opacity(0.6))
        }
    }
}

/// PRINT RUN 1/1, at the foot of every card
struct CardFoot: View {
    var tint: Color = K.orange
    var words: Color = .white
    var body: some View {
        (Text("PRINT RUN ").foregroundColor(words) + Text("1/1").foregroundColor(tint))
            .font(.system(size: 14, weight: .heavy)).tracking(0.6)
    }
}

private struct BigStars: View {
    var score: Int
    var size: CGFloat
    var colour: Color = .white
    /// ★★★★½: whole stars, then a half if there is one, as the mock has it
    var body: some View {
        let n = max(0, min(10, score)), half = n % 2 == 1
        let whole = String(repeating: "★", count: n / 2)
        // out of five: what's left of the five shows faintly
        let empty = String(repeating: "★", count: max(0, 5 - n / 2 - (half ? 1 : 0)))
        (Text(whole).foregroundColor(colour) + Text(half ? "½" : "").foregroundColor(colour) + Text(empty).foregroundColor(colour.opacity(0.25)))
            .font(.system(size: size, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel("\(Score.stars(score)) stars")
    }
}

/// one log: A, the poster big on orange; B, the still fading into black
struct LogCard: View {
    var entry: Entry
    var work: Work
    var who: Profile?
    var look: ShareLook

    var body: some View {
        switch look {
        case .poster: poster
        case .still: still
        }
    }

    private var note: String? {
        guard let n = entry.note, !n.isEmpty, !Spoiler.hasOne(n) else { return nil }
        return Spoiler.plain(n)
    }

    private var poster: some View {
        VStack(spacing: 0) {
            Poster(work: work, width: 196, radius: 10)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                .padding(.top, 44)
            Text(work.title).font(.system(size: 28, weight: .heavy)).foregroundStyle(K.onOrange)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .padding(.top, 22).padding(.horizontal, 24)
            BigStars(score: entry.score, size: 34, colour: K.onOrange).padding(.top, 6)
            if let note {
                Text("“\(note)”").font(.system(size: 17, weight: .semibold)).foregroundStyle(K.onOrange)
                    .multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.8)
                    .padding(.horizontal, 30).padding(.top, 12)
            }
            HStack(spacing: 8) {
                CharacterView(who, size: 30)
                Text(who?.handle ?? "").font(.system(size: 16, weight: .bold)).foregroundStyle(K.onOrange)
            }
            .padding(.top, 16)
            Spacer(minLength: 0)
            CardFoot(tint: K.onOrange, words: K.onOrange).padding(.bottom, 26)
        }
        .frame(width: 360, height: 640)
        .background(K.orange)
        .environment(\.faceGroundInk, 0)
        .environment(\.colorScheme, .dark)
    }

    private var still: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear.frame(width: 360, height: 360)
                    .overlay { Still(work: work) }.clipped()
                LinearGradient(colors: [.clear, .clear, .black], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 360)
            VStack(alignment: .leading, spacing: 8) {
                Text(subline(work).uppercased()).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                Text(work.title).font(.system(size: 32, weight: .heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                BigStars(score: entry.score, size: 30, colour: K.orange)
                if let note {
                    Text("“\(note)”").font(.system(size: 17)).foregroundStyle(.white.opacity(0.9)).lineLimit(4).minimumScaleFactor(0.8).padding(.top, 4)
                }
                HStack(spacing: 8) {
                    CharacterView(who, size: 28)
                    Text(who?.handle ?? "").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 26).padding(.top, -40)
            Spacer(minLength: 0)
            CardFoot().frame(maxWidth: .infinity).padding(.bottom, 26)
        }
        .frame(width: 360, height: 640)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }
}

/// what you finished in the last seven days, up to four, with your stars
struct WeekCard: View {
    var week: ShareCards.Week
    var who: Profile
    var snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(who.handle)'s week").font(.system(size: 34, weight: .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text("\(week.count) finished · \(week.mix)").font(.system(size: 15)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.top, 4)
            let few = week.entries.count <= 2
            let cols = week.entries.count == 1 ? 1 : 2
            // a light week sits in the middle of the card with its titles, rather than at the
            // top with half the card empty under it
            if few { Spacer(minLength: 0) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: cols), spacing: 12) {
                ForEach(week.entries) { e in
                    let w = e.work ?? snap.work(e.workId)
                    VStack(alignment: .leading, spacing: 8) {
                        Poster(work: w, width: cols == 1 ? 220 : 148, radius: 8)
                            .overlay(alignment: .bottomTrailing) {
                                Text(Score.label(e.score)).font(.system(size: 14, weight: .heavy)).foregroundStyle(K.orange)
                                    .padding(.horizontal, 8).frame(height: 24).background(Capsule().fill(.black.opacity(0.9))).padding(8)
                            }
                        if few, let w {
                            Text(w.title).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                                .frame(width: cols == 1 ? 220 : 148, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 22)
            Spacer(minLength: 0)
            CardFoot().frame(maxWidth: .infinity).padding(.bottom, 26)
        }
        .padding(.horizontal, 26).padding(.top, 40)
        .frame(width: 360, height: 640)
        .background(LinearGradient(colors: [Color(hex: 0x2A1710), .black], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
}

/// a room's top five of the year, and never who logged them
struct RoomYearCard: View {
    var room: Room
    var picks: [ShareCards.Pick]
    var year: String
    var snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(room.name.uppercased()) · \(year)").font(.system(size: 13, weight: .heavy)).tracking(0.8).foregroundStyle(K.orange).lineLimit(1)
            Text("Our year").font(.system(size: 34, weight: .heavy)).foregroundStyle(.white).padding(.top, 2)
            VStack(spacing: 0) {
                ForEach(Array(picks.enumerated()), id: \.offset) { i, p in
                    let w = snap.work(p.workId)
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.system(size: 18, weight: .heavy)).foregroundStyle(i == 0 ? K.orange : .white.opacity(0.6)).frame(width: 18)
                        Poster(work: w, width: 40, radius: 5)
                        Text(w?.title ?? "").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                            .lineLimit(2).minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        Text(Score.label(Int(p.average.rounded()))).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).fixedSize()
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
                }
            }
            .padding(.top, 18)
            Spacer(minLength: 0)
            CardFoot().frame(maxWidth: .infinity).padding(.bottom, 26)
        }
        .padding(.horizontal, 26).padding(.top, 40)
        .frame(width: 360, height: 640)
        .background(LinearGradient(colors: [Color(hex: 0x1C2340), .black], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
}
