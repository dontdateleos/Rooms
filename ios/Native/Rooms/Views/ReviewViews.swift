import SwiftUI
import RoomsKit

/// the shark's fin, the mark for a show that fell off
struct FinShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.52, y: r.minY),
                       control: CGPoint(x: r.minX + r.width * 0.4, y: r.minY + r.height * 0.55))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY),
                       control: CGPoint(x: r.minX + r.width * 0.62, y: r.minY + r.height * 0.7))
        p.closeSubpath()
        return p
    }
}

/// "S1 4½★ → S3 2★"
func sharkLine(_ s: Review.Shark) -> String {
    "S\(s.peakSeason) \(Score.label(s.peak)) → S\(s.fellSeason) \(Score.label(s.low))"
}

// MARK: your year in review

/// Your year as full-screen slides: swipe or tap through them (as Wrapped was on the web).
/// One of them is the show that jumped the shark for you, and one is your room's worst.
struct YearStoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var year: String
    var startAt: Slide.Name? = nil
    @State private var page = 0
    @State private var sharing: ShareImage?

    struct Slide: Identifiable {
        enum Name: String { case intro, numbers, top, symbols, shark, worst, gaveUp, outro }
        var name: Name
        var colour: Color
        var id: String { name.rawValue }
    }

    var body: some View {
        // opened, so Home's card has done its job
        story.onAppear { if !model.service.isDemo || model.launch.screen == .yearcard { UserDefaults.standard.set(year, forKey: HomeYearCard.key) } }
    }

    @ViewBuilder private var story: some View {
        if let s = model.snapshot {
            let room = s.rooms.first
            // the room's whole year, not just the newest of it the feed holds
            let theirs = s.taste.isEmpty ? s.feed : s.taste.filter { $0.userId != s.me.id }
            let entries = s.mine + s.myParts + theirs
            let members = Set(room.map { s.members(of: $0.id) } ?? [s.me.id])
            let order = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, Library.ranked(s, kind: $0).placed) })
            let y = Review.year(year, me: s.me.id, entries: entries, members: members, order: order) { s.work($0)?.kind }
            // what goes on a picture leaves out anything you kept to yourself
            let sent = Review.year(year, me: s.me.id, entries: entries, members: members, forShare: true, order: order) { s.work($0)?.kind }
            let slides = slides(y, room: room)
            // the first page is orange: ink on it, white on the dark ones
            let over = slides.indices.contains(page) && slides[page].name == .intro ? K.onOrange : Color.white
            ZStack(alignment: .top) {
                (slides.indices.contains(page) ? slides[page].colour : .black).ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.3), value: page)
                TabView(selection: $page) {
                    ForEach(slides.indices, id: \.self) { i in
                        slide(slides[i].name, slides[i].name == .outro ? sent : y, s, room: room)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, 26).padding(.top, 70).padding(.bottom, 84)
                            .contentShape(Rectangle())
                            // a tap on the right goes on, on the left goes back; a swipe works too
                            .gesture(SpatialTapGesture().onEnded { t in
                                step(t.location.x > 130 ? 1 : -1, of: slides.count)
                            })
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(edges: .bottom)
                VStack(spacing: 14) {
                    HStack(spacing: 4) {
                        ForEach(slides.indices, id: \.self) { i in
                            Capsule().fill(over.opacity(i <= page ? 1 : 0.3)).frame(height: 3)
                        }
                    }
                    HStack {
                        Text("YOUR \(year)").font(.system(size: 12, weight: .bold)).tracking(0.8).foregroundStyle(over.opacity(0.75))
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(over)
                                .frame(width: 34, height: 34).background(Circle().fill(over.opacity(0.18)))
                        }
                        .accessibilityLabel("Close")
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8)
                // a picture of this slide, to send or post
                if slides.indices.contains(page), canShare(slides[page].name, sent) {
                    VStack {
                        Spacer()
                        Button {
                            Haptics.tap()
                            guard let img = picture(slides[page], sent, s, room: room, words: over) else { Haptics.nope(); return }
                            sharing = ShareImage(image: img)
                        } label: {
                            Label("Share this", systemImage: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                                .frame(maxWidth: .infinity).frame(height: 50)
                                .background(Capsule().fill(.white))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 26).padding(.bottom, 14)
                    }
                }
            }
            .sheet(item: $sharing) { ActivitySheet(items: [$0.image]).presentationDetents([.medium, .large]) }
            .preferredColorScheme(.dark)
            .task {
                // the covers, so a picture sent off a slow line still has them
                var ids: [String] = y.top.map(\.workId)
                ids += sent.top.map(\.workId)
                ids += y.gaveUp.prefix(6).map(\.workId)
                if let w = y.shark?.show { ids.append(w) }
                if let w = y.roomWorst?.workId { ids.append(w) }
                let urls = ids.compactMap { s.work($0)?.coverURL }
                await withTaskGroup(of: Void.self) { g in for u in urls { g.addTask { _ = await ImageStore.shared.image(u) } } }
            }
            .task {
                // the pages settle on the first one as they appear, so move once they have
                guard let n = startAt, let i = slides.firstIndex(where: { $0.name == n }) else { return }
                try? await Task.sleep(for: .milliseconds(400))
                page = i
            }
        }
    }

    /// a slide as the picture you send; the last one is the whole year's
    private func picture(_ sl: Slide, _ sent: Review.Year, _ s: Snapshot, room: Room?, words: Color) -> UIImage? {
        if sl.name == .outro { return renderShare(YearPoster(year: sent, mix: kinds(sent), snap: s), model: model) }
        let card = ShareFrame(colour: sl.colour, kicker: "MY \(year)", words: words) { slide(sl.name, sent, s, room: room, forShare: true) }
        return renderShare(card, model: model)
    }

    /// nothing to send from a slide that's empty, or that's only what you kept to yourself
    private func canShare(_ n: Slide.Name, _ sent: Review.Year) -> Bool {
        switch n {
        case .intro, .numbers, .outro: sent.finished > 0
        case .top: !sent.top.isEmpty
        case .shark: sent.shark != nil
        case .gaveUp: !sent.gaveUp.isEmpty
        case .symbols, .worst: true
        }
    }

    private func step(_ d: Int, of n: Int) {
        let next = page + d
        guard next >= 0 else { return }
        guard next < n else { dismiss(); return }
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.3)) { page = next }
    }

    private func slides(_ y: Review.Year, room: Room?) -> [Slide] {
        var out = [Slide(name: .intro, colour: K.orange)]
        if y.finished > 0 {
            out.append(Slide(name: .numbers, colour: Color(hexString: "#C8430B")))
            out.append(Slide(name: .top, colour: Color(hexString: "#4F0D45")))
        }
        if Symbols.year(mineThisYear).count >= 3 { out.append(Slide(name: .symbols, colour: Color(hexString: "#2B2620"))) }
        if y.shark != nil { out.append(Slide(name: .shark, colour: Color(hexString: "#0B2A4A"))) }
        if y.roomWorst != nil, room != nil { out.append(Slide(name: .worst, colour: Color(hexString: "#710527"))) }
        if !y.gaveUp.isEmpty { out.append(Slide(name: .gaveUp, colour: Color(hexString: "#013D4E"))) }
        out.append(Slide(name: .outro, colour: Color(hexString: "#151320")))
        return out
    }

    /// "88 films · 31 shows · 17 books · 6 games", leaving out the kinds you had none of
    private func kinds(_ y: Review.Year) -> String {
        Kind.allCases.compactMap { k in
            let n = y.byKind[k] ?? 0
            let p = k.plural.lowercased()
            return n > 0 ? "\(n) \(n == 1 ? String(p.dropLast()) : p)" : nil
        }.joined(separator: " · ")
    }

    /// what you liked this year (3½★ and up), for why you liked it
    private var mineThisYear: [Entry] {
        (model.snapshot?.mine ?? []).filter { $0.ratedOn.hasPrefix(year) && $0.score >= 7 && !$0.gaveUp }
    }

    /// what you said most, in words: "kept me hooked", 12 times
    private var mostSaid: (key: String, n: Int)? {
        Reasons.tally(mineThisYear).first { !$0.key.hasPrefix("person:") && Symbols.reason($0.key) != nil }
    }

    private func big(_ t: String, _ size: CGFloat = 40) -> some View {
        Text(t).font(.system(size: size, weight: .black)).tracking(-1).foregroundStyle(.white)
            .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
    }

    private func small(_ t: String) -> some View {
        Text(t).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func slide(_ n: Slide.Name, _ y: Review.Year, _ s: Snapshot, room: Room?, forShare: Bool = false) -> some View {
        switch n {
        case .intro:
            // the year as a badge: its last two digits cut out of black blocks
            VStack(spacing: 0) {
                Spacer()
                CutNumber(text: String(year.suffix(2)), height: 190, colour: .black, rolls: !forShare)
                Text(y.finished == 0 ? "Your \(year)" : y.headline)
                    .font(.system(size: 38, weight: .black)).tracking(-1).foregroundStyle(.black)
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                    .padding(.top, 34)
                Text(y.finished == 0 ? "Log what you finish and your year fills in here." : kinds(y))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.black.opacity(0.65))
                    .multilineTextAlignment(.center).padding(.top, 10)
                Spacer()
            }
        case .numbers:
            VStack(alignment: .leading, spacing: 18) {
                Spacer()
                Text(y.byParts ? "What you watched" : "What you finished").font(.system(size: 18, weight: .bold)).foregroundStyle(.white.opacity(0.8))
                ForEach(Kind.allCases.filter { (y.byKind[$0] ?? 0) > 0 }, id: \.self) { k in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(y.byKind[k] ?? 0)").font(.system(size: 64, weight: .black)).foregroundStyle(.white).monospacedDigit()
                        Text(y.byKind[k] == 1 ? String(k.plural.dropLast()) : k.plural).font(.system(size: 22, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                    }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .top:
            VStack(alignment: .leading, spacing: 14) {
                Spacer()
                big("Your best of \(year)", 34).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                ForEach(y.top.indices, id: \.self) { i in
                    let e = y.top[i]
                    let w = s.work(e.workId) ?? e.work
                    HStack(spacing: 14) {
                        Text("\(i + 1)").font(.system(size: 26, weight: .black)).foregroundStyle(.white.opacity(0.5)).frame(width: 24)
                        Poster(work: w, width: 46, radius: 5)
                        Text(w?.title ?? "").font(.system(size: 18, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                        Spacer(minLength: 6)
                        Text(Score.label(e.score)).font(.system(size: 16, weight: .bold)).foregroundStyle(Color(hexString: "#FFD60A"))
                    }
                }
                Spacer()
            }
        case .symbols:
            VStack(alignment: .leading, spacing: 14) {
                big("Why you\nliked things", 38).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                SymbolScatter(items: Symbols.year(mineThisYear)).frame(maxWidth: .infinity, maxHeight: .infinity)
                if let m = mostSaid {
                    Text("\u{201C}\(m.key)\u{201D}, \(m.n == 1 ? "once" : "\(m.n) times").")
                        .font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                }
            }
        case .shark:
            if let sh = y.shark {
                let w = s.work(sh.show)
                VStack(spacing: 18) {
                    Spacer()
                    FinShape().fill(K.orange).frame(width: 100, height: 84)
                    big("It jumped\nthe shark", 44)
                    HStack(spacing: 14) {
                        Poster(work: w, width: 76, radius: 7)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(w?.title ?? "").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white).lineLimit(2)
                            Text(sharkLine(sh)).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .padding(.top, 6)
                    Spacer()
                }
            }
        case .worst:
            if let p = y.roomWorst, let room {
                let w = s.work(p.workId)
                VStack(spacing: 18) {
                    Spacer()
                    Text("\(room.name)'s worst of \(year)").font(.system(size: 15, weight: .bold)).tracking(0.5)
                        .textCase(.uppercase).foregroundStyle(.white.opacity(0.75))
                    Poster(work: w, width: 150, radius: 10).shadow(color: .black.opacity(0.4), radius: 18, y: 12)
                    big(w?.title ?? "", 32)
                    small(String(format: "%@ average", Score.label(Int(p.average.rounded()))))
                    HStack(spacing: 14) {
                        ForEach(p.scores.sorted { $0.key < $1.key }, id: \.key) { item in
                            VStack(spacing: 4) {
                                CharacterView(s.person(item.key), size: FaceSize.row)
                                Text(Score.label(item.value)).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            }
                        }
                    }
                    Spacer()
                }
            }
        case .gaveUp:
            VStack(spacing: 18) {
                Spacer()
                big(y.gaveUp.count == 1 ? "You walked away\nfrom one" : "You walked away\nfrom \(y.gaveUp.count)", 38)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(90), spacing: 12), count: 3), spacing: 12) {
                    ForEach(y.gaveUp.prefix(6)) { e in Poster(work: s.work(e.workId) ?? e.work, width: 90, radius: 7) }
                }
                small("Life's too short.")
                Spacer()
            }
        // the whole year on one picture, as it goes out when you share it
        case .outro where y.finished > 0:
            GeometryReader { g in
                let k = min(g.size.width / 360, g.size.height / 640)
                YearPoster(year: y, mix: kinds(y), snap: s)
                    .scaleEffect(k)
                    .frame(width: 360 * k, height: 640 * k)
                    .clipShape(RoundedRectangle(cornerRadius: 24 * k, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.top, 14)
        case .outro:
            VStack(spacing: 22) {
                Spacer()
                CharacterView(s.me, size: FaceSize.big)
                big("That was \(year)", 40)
                small("See you next year.")
                Button { dismiss() } label: {
                    Text("Done").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(.white))
                }
                .buttonStyle(.plain).padding(.top, 10)
                Spacer()
            }
        }
    }
}

extension Review.Year {
    /// "16 things, finished."; or for a year of seasons and episodes, "3 shows, bit by bit."
    var headline: String {
        byParts ? "\(finished) \(finished == 1 ? "show" : "shows"),\nbit by bit."
            : "\(finished) \(finished == 1 ? "thing" : "things"),\nfinished."
    }
}

/// Home in December and January: your year in review, one tap away (the owner's pick, 2B). The
/// one time a year Home goes orange. It goes once you've opened the year, from anywhere, or closed it
struct HomeYearCard: View {
    @Environment(AppModel.self) private var model
    var year: Review.Year
    var close: () -> Void

    static let key = "yearCardDone"

    /// what you finished in it, counted as the review itself counts
    static func of(_ y: String, _ s: Snapshot) -> Review.Year? {
        Review.year(y, me: s.me.id, entries: s.mine + s.myParts, members: []) { s.work($0)?.kind }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button { Haptics.tap(); model.yearStoryAt = nil; model.yearStory = year.year } label: {
                HStack(spacing: 16) {
                    CutNumber(text: String(year.year.suffix(2)), height: 76, colour: K.onOrange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(year.headline).font(.fit(size: 22, weight: .heavy)).tracking(-0.6)
                            .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                        HStack(spacing: 4) {
                            Text("See your year")
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        }
                        .font(.fit(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(K.onOrange)
                    Spacer(minLength: 30)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("yearcard")
            .accessibilityLabel("Your \(year.year) in review. \(year.headline.replacingOccurrences(of: "\n", with: " "))")
            Button { Haptics.tap(); close() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(K.onOrange)
                    .frame(width: 30, height: 30).background(Circle().fill(K.onOrange.opacity(0.13)))
                    .frame(width: 50, height: 50).contentShape(Rectangle())
            }
            .accessibilityLabel("Don't show this")
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.orange))
        .padding(.horizontal, K.gutter)
    }
}

/// your year on one picture: its number cut out, how much you finished, your five best, and
/// whose it is. Nothing you kept to yourself is on it (Review.year, forShare)
struct YearPoster: View {
    var year: Review.Year
    var mix: String
    var snap: Snapshot

    var body: some View {
        let covers = year.top.map { snap.work($0.workId) ?? $0.work }
        let width: CGFloat = covers.count > 3 ? 84 : 98
        VStack(spacing: 0) {
            CutNumber(text: String(year.year.suffix(2)), height: 116, colour: K.onOrange, rolls: false)
            Text(year.headline)
                .font(.system(size: 36, weight: .black)).tracking(-1).foregroundStyle(K.onOrange)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                .padding(.top, 14)
            Text(mix).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.onOrange)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.top, 6)
            VStack(spacing: 8) {
                row(Array(covers.prefix(3)), width)
                if covers.count > 3 { row(Array(covers.dropFirst(3)), width) }
            }
            .padding(.top, 16)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                CharacterView(snap.me, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(snap.me.handle).font(.system(size: 17, weight: .heavy)).foregroundStyle(K.onOrange).lineLimit(1)
                    Text("on Print Run, free on the App Store").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(K.onOrange)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 20)
        .frame(width: 360, height: 640)
        .background(K.orange)
        .environment(\.faceGroundInk, 0)
        .environment(\.colorScheme, .dark)
    }

    private func row(_ ws: [Work?], _ width: CGFloat) -> some View {
        HStack(spacing: 8) { ForEach(ws.indices, id: \.self) { i in Poster(work: ws[i], width: width, radius: 7) } }
    }
}

/// your reasons as cut-out symbols scattered across the slide, bigger the more you picked them
struct SymbolScatter: View {
    var items: [(symbol: String, n: Int)]
    /// where each goes, biggest first: x, y as a share of the space, and a slight turn
    private static let spots: [(CGFloat, CGFloat, Double)] = [
        (0.30, 0.38, -8), (0.74, 0.22, 6), (0.70, 0.66, -4), (0.18, 0.78, 10), (0.50, 0.10, -12),
        (0.14, 0.12, 8), (0.88, 0.46, -10), (0.46, 0.86, 4), (0.90, 0.88, 12), (0.50, 0.58, -6),
    ]
    var body: some View {
        GeometryReader { g in
            let top = Double(items.first?.n ?? 1)
            let unit = min(g.size.width, g.size.height)
            ForEach(Array(items.prefix(Self.spots.count).enumerated()), id: \.offset) { i, item in
                let s = Self.spots[i]
                let size = unit * (0.14 + 0.2 * CGFloat(Double(item.n) / top))
                Cut(name: item.symbol, size: size).foregroundStyle(.white)
                    .rotationEffect(.degrees(s.2))
                    .position(x: g.size.width * s.0, y: g.size.height * s.1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(items.map(\.symbol).joined(separator: ", "))
    }
}

// MARK: your room's month in awards

/// On the 1st, through the first week, each room gets last month's awards at the top of its
/// Feed: Best, Most argued, Jumped the shark and Gave up, a card each to swipe across.
struct AwardsRow: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    var room: Room
    /// everything the room logged in the month, and the seasons they've scored before it
    var logs: [Entry]
    var month: String
    /// false: this month's, so far
    var final = true
    var daysLeft = 0
    @State private var all = false
    /// the title tapped in the sheet, opened once it's down
    @State private var next: Work?

    /// the snapshot, knowing the titles only the month's logs have
    private var named: Snapshot {
        var s = snap
        for e in logs { if let w = e.work, s.works[w.id] == nil { s.works[w.id] = w } }
        return s
    }
    private var monthName: String { Self.name(month) }
    private static func name(_ m: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"
        let out = DateFormatter(); out.dateFormat = "MMMM"
        return f.date(from: m).map(out.string) ?? m
    }
    /// the day they're final, the way the phone writes dates
    private var finalDay: String {
        let p = month.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2, let d = Stamp.date(String(format: "%04d-%02d-01", p[1] == 12 ? p[0] + 1 : p[0], p[1] == 12 ? 1 : p[1] + 1)) else { return "" }
        return d.formatted(.dateTime.day().month(.wide))
    }

    var body: some View {
        let snap = named
        let aw = Review.awards(month: month, entries: logs, members: Set(snap.members(of: room.id))).filter { snap.work($0.workId) != nil }
        if !aw.isEmpty {
            // one low row (the owner's pick, 1A), so the room's posts start near the top; a tap
            // opens them all with who gave what
            VStack(alignment: .leading, spacing: 10) {
                Button { Haptics.tap(); all = true } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(final ? "\(monthName)'s awards" : "\(monthName) so far").font(.fit(size: 16, weight: .bold)).foregroundStyle(K.text)
                        Spacer()
                        Text(final ? "Final" : "\(daysLeft) \(daysLeft == 1 ? "day" : "days") to go").font(K.sub).monospacedDigit().foregroundStyle(K.secondary)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(K.tertiary)
                    }
                    .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, K.gutter)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(aw, id: \.kind) { a in
                            Button { Haptics.tap(); all = true } label: { AwardChip(award: a, work: snap.work(a.workId)) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens the awards")
                        }
                    }
                    .padding(.horizontal, K.gutter)
                }
                .scrollIndicators(.hidden)
            }
            .sheet(isPresented: $all, onDismiss: { if let w = next { next = nil; model.open(.title(w)) } }) {
                AwardsSheet(awards: aw, snap: snap, room: room, monthName: monthName, finalDay: finalDay,
                            final: final, daysLeft: daysLeft) { next = $0; all = false }
            }
            .onAppear { if model.launch.screen == .awardsall { all = true } }
        }
    }
}

/// an award on one line: the cover, which one, the title
private struct AwardChip: View {
    var award: Review.Award
    var work: Work?
    var body: some View {
        let label = AwardCard.label(award.kind, soFar: false)
        HStack(spacing: 10) {
            Poster(work: work, width: 36, radius: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if award.kind == .shark { FinShape().fill(label.colour).frame(width: 11, height: 9) }
                    Text(award.kind == .shark ? "Shark" : label.text).font(.fit(size: 11, weight: .heavy)).tracking(0.5).textCase(.uppercase)
                        .foregroundStyle(label.colour)
                }
                Text(work?.title ?? "").font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: 186)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(K.card))
        .accessibilityElement(children: .combine)
    }
}

/// all of a room's awards for the month, with who gave what, each one to send as a picture
private struct AwardsSheet: View {
    @Environment(AppModel.self) private var model
    var awards: [Review.Award]
    var snap: Snapshot
    var room: Room
    var monthName: String
    var finalDay: String
    var final: Bool
    var daysLeft: Int
    /// a title's page can't open over this sheet, so it closes first
    var open: (Work) -> Void
    @State private var sharing: ShareImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(monthName)'s awards").font(K.title).foregroundStyle(K.text)
                    Text(room.name + (final ? "" : " · so far")).font(K.sub).foregroundStyle(K.secondary)
                }
                .padding(.bottom, 4)
                ForEach(awards, id: \.kind) { a in
                    AwardCard(award: a, snap: snap, soFar: !final, open: open)
                        .overlay(alignment: .topTrailing) {
                            Button { share(a) } label: {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(K.secondary)
                                    .frame(width: 30, height: 30).background(Circle().fill(K.raised))
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(3)
                            .accessibilityLabel("Share this award")
                        }
                }
                if !final {
                    // the days left, cut out; the last digit rolls down into place each time you come
                    HStack(spacing: 14) {
                        CutNumber(text: "\(daysLeft)", height: 64, colour: K.orange, down: true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(daysLeft == 1 ? "day to go" : "days to go").font(.fit(size: 18, weight: .bold)).foregroundStyle(K.text)
                            Text("Final on \(finalDay).").font(K.sub).foregroundStyle(K.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(K.card))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, K.gutter).padding(.top, 28).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
        .sheet(item: $sharing) { ActivitySheet(items: [$0.image]).presentationDetents([.medium, .large]) }
    }

    private func share(_ a: Review.Award) {
        Haptics.tap()
        let card = ShareFrame(colour: Color(hexString: "#151320"), kicker: "\(room.name) · \(monthName)".uppercased()) {
            VStack(alignment: .leading, spacing: 16) {
                Text("The month's awards").font(.system(size: 30, weight: .black)).foregroundStyle(.white)
                AwardCard(award: a, snap: snap, soFar: !final)
            }
        }
        sharing = renderShare(card, model: model).map { ShareImage(image: $0) }
    }
}

private struct AwardCard: View {
    var award: Review.Award
    var snap: Snapshot
    var soFar = false
    var open: (Work) -> Void = { _ in }

    private var label: (text: String, colour: Color) { Self.label(award.kind, soFar: soFar) }
    static func label(_ kind: Review.Award.Kind, soFar: Bool) -> (text: String, colour: Color) {
        let more = soFar ? " so far" : ""
        switch kind {
        case .best: return ("Best" + more, Color(hexString: "#FFD60A"))
        case .argued: return ("Most argued" + more, Color(hexString: "#91C6F8"))
        case .shark: return (soFar ? "Shark so far" : "Jumped the shark", K.orange)
        case .gaveUp: return ("Gave up" + more, K.secondary)
        }
    }

    private func name(_ id: String) -> String { id == snap.me.id ? "you" : snap.person(id)?.handle ?? "someone" }

    private var line: String {
        let vs = award.scores.values
        switch award.kind {
        case .best:
            let avg = Int((Double(vs.reduce(0, +)) / Double(max(1, vs.count))).rounded())
            return vs.count == 1 ? "\(Score.label(avg)) from \(name(award.scores.keys.first!))" : "\(Score.label(avg)) from \(vs.count) of you"
        case .argued: return "\(Score.label(vs.max() ?? 0)) to \(Score.label(vs.min() ?? 0))"
        case .shark: return award.shark.map(sharkLine) ?? ""
        case .gaveUp: return award.quit.count == 1 ? "\(name(award.quit[0]).capitalized(with: nil)) stopped" : "\(award.quit.count) of you stopped"
        }
    }

    private var faces: [(id: String, score: Int?)] {
        switch award.kind {
        case .best, .argued: return award.scores.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
        case .shark: return (award.shark?.who ?? []).map { ($0, nil) }
        case .gaveUp: return award.quit.map { ($0, nil) }
        }
    }

    var body: some View {
        let w = snap.work(award.workId)
        let hi = award.kind == .shark
        Button { if let w { open(w) } } label: {
            HStack(alignment: .top, spacing: 14) {
                Poster(work: w, width: 70, radius: 7)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if hi { FinShape().fill(label.colour).frame(width: 13, height: 11) }
                        Text(label.text).font(.fit(size: 11.5, weight: .heavy)).tracking(0.6).textCase(.uppercase)
                            .foregroundStyle(label.colour)
                    }
                    Text(w?.title ?? "").font(.fit(size: 17, weight: .bold)).foregroundStyle(K.text).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(line).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                    Spacer(minLength: 2)
                    FaceStack(people: faces.prefix(5).map { snap.person($0.id) })
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(height: 132, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(hi ? K.orange.opacity(0.14) : K.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(hi ? K.orange : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: sending a card

struct ShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// the system's share sheet, for a picture
struct ActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// a slide or an award as a picture to send: Stories-shaped, on its own colour, with the mark
/// and the app's name at the foot
struct ShareFrame<Content: View>: View {
    var colour: Color
    var kicker: String
    var words: Color = .white
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Text(kicker).font(.system(size: 12, weight: .bold)).tracking(0.8).foregroundStyle(words.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 16)
            content
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                FanMark().fill(words).frame(width: 22, height: 18)
                Text("Print Run").font(.system(size: 15, weight: .heavy)).foregroundStyle(words)
            }
        }
        .padding(26)
        .frame(width: 360, height: 640)
        .background(colour)
        .environment(\.colorScheme, .dark)
    }
}

/// draws a view into a picture at 3x (covers already on screen come from memory)
@MainActor func renderShare<V: View>(_ v: V, model: AppModel) -> UIImage? {
    let r = ImageRenderer(content: v.environment(model))
    r.scale = 3
    return r.uiImage
}
