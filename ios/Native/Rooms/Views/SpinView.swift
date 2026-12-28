import SwiftUI
import RoomsKit

/// Tonight's reel (the owner's pick, B): flick the covers with your thumb, feel a tick for each,
/// and it stops on one. Which one is settled before they move (Spin.next), so a harder flick
/// changes nothing. "How long have you got?" is the one question, and you can leave it alone.
struct SpinView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    /// a room's own reel: what two or more of them want. nil is your Up next
    var only: RoomWants?
    @State private var time = Spin.Time.any
    /// what's on the reel, in the order it runs, held still until you change how long you've got
    @State private var reel: [Work] = []
    @State private var line = ""
    /// the answers with something behind them
    @State private var open: Set<Spin.Time> = [.any]
    /// where the reel is when it isn't moving, in covers
    @State private var rest: Double = 0
    @State private var run: Run?
    @State private var grab: Double?
    @State private var landed: Work?
    /// where the one it stopped on streams
    @State private var on: String?
    @State private var known: [String: Work] = [:]
    @State private var opened: Work?

    /// the most covers a reel holds: past this it's a different handful each time you open it
    private static let most = 24

    private struct Run {
        var id = UUID()
        var from: Double
        var to: Double
        var began = Date()
        var length: Double
        func at(_ d: Date) -> Double {
            let u = min(1, max(0, d.timeIntervalSince(began) / length))
            return from + (to - from) * (1 - pow(1 - u, 3.2))
        }
    }

    var body: some View {
        GeometryReader { g in
            // a short phone, or big type, gives the covers less room, so the buttons always fit
            let tall = min(300, max(90, g.size.height - 440 * K.textScale))
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(landed == nil ? "Flick to spin." : "Tonight, then.").font(K.title).foregroundStyle(K.text)
                        .contentTransition(.opacity)
                    Text(line).font(.fit(size: 15)).foregroundStyle(K.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, K.gutter).padding(.top, 30)
                Spacer(minLength: 12)
                TimelineView(.animation(paused: run == nil)) { t in
                    let at = run?.at(t.date) ?? rest
                    VStack(spacing: 18) {
                        covers(at, height: tall, width: g.size.width)
                        Text(centre(at)?.title ?? " ").font(K.title).foregroundStyle(K.text)
                            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, K.gutter)
                    }
                    .frame(maxWidth: .infinity)
                    .onChange(of: Int(at.rounded())) { _, _ in if run != nil || grab != nil { Haptics.tick() } }
                }
                answer.opacity(landed == nil ? 0 : 1).allowsHitTesting(landed != nil).accessibilityHidden(landed == nil)
                Spacer(minLength: 12)
                howLong
            }
        }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { TitlePage(hit: $0).environment(\.pushed, true) }
        .task { await start() }
    }

    // MARK: the reel

    /// the covers go round and round: each has its own place on a ring and keeps it, so a picture
    /// that's loaded stays loaded as they fly past
    private func covers(_ at: Double, height: CGFloat, width: CGFloat) -> some View {
        let w = height * 2 / 3
        let n = reel.count
        // a short reel goes round more than once, so there's always one either side
        let ring = n == 0 ? 0 : n * max(1, Int((7 / Double(n)).rounded(.up)))
        return ZStack {
            ForEach(0..<ring, id: \.self) { k in
                let off = Double(k) - at
                let d = off - Double(ring) * (off / Double(ring)).rounded()
                let away = min(1, abs(d))
                Poster(work: reel[k % n], width: w, radius: 10)
                    .id("\(k):\(reel[k % n].id)")
                    .scaleEffect(1 - away * 0.16)
                    .opacity(abs(d) > 2.4 ? 0 : 1 - away * (landed == nil ? 0.45 : 0.72))
                    .offset(x: d * (w + 8))
            }
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(K.orange, lineWidth: 4)
                .frame(width: w + 8, height: height + 8)
        }
        .frame(width: width, height: height + 8)
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { v in
                guard run == nil else { return }
                let base = grab ?? rest
                grab = base
                rest = base - v.translation.width / (w + 8)
            }
            .onEnded { v in
                guard run == nil, let base = grab else { return }
                let far = v.predictedEndTranslation.width
                if abs(far) > 80 || abs(v.translation.width) > w / 2 {
                    spin(forward: far < 0)
                } else {
                    // not a flick: back to where it was
                    move(to: base, over: 0.25)
                }
            })
        .onTapGesture {
            guard run == nil else { return }
            if let landed { Haptics.tap(); opened = landed } else { spin() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("reel")
        .accessibilityLabel(landed.map { "Stopped on \($0.title)" } ?? "\(reel.count) covers on a reel")
        .accessibilityHint(landed == nil ? "Spins it" : "Opens its page")
        .accessibilityAddTraits(.isButton)
    }

    private func centre(_ at: Double) -> Work? {
        reel.isEmpty ? nil : reel[Spin.place(Int(at.rounded()), of: reel.count)]
    }

    private func spin(forward: Bool = true, to chosen: String? = nil) {
        guard run == nil, !reel.isEmpty else { return }
        // counted from the cover it was resting on, so a thumb part way across one can't change it
        let from = Int((grab ?? rest).rounded())
        let last = landed.flatMap { l in reel.firstIndex { $0.id == l.id } }
        let target = chosen.flatMap { id in reel.firstIndex { $0.id == id } } ?? Spin.next(count: reel.count, last: last)
        withAnimation(.easeOut(duration: 0.15)) { landed = nil }
        on = nil
        Haptics.ready()
        let to = Double(Spin.stop(from: from, on: target, count: reel.count, forward: forward))
        // Reduce Motion: no flying past, it's just there
        move(to: to, over: calm ? 0 : 3.4) { stopped(on: reel[target]) }
    }

    /// runs the reel to a place, slowing as it gets there
    private func move(to: Double, over length: Double, then: @escaping () -> Void = {}) {
        grab = nil
        guard length > 0 else { rest = to; then(); return }
        let r = Run(from: rest, to: to, length: length)
        run = r
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(length))
            // you changed how long you've got while it was going
            guard run?.id == r.id else { return }
            rest = to; run = nil
            then()
        }
    }

    private func stopped(on w: Work) {
        Haptics.done()
        withAnimation(.easeOut(duration: 0.25)) { landed = w }
        UIAccessibility.post(notification: .announcement, argument: "Tonight, then. \(w.title)")
        guard w.kind == .film || w.kind == .tv else { return }
        Task { @MainActor in
            guard let got = await model.catalog.watch(w, region: Locale.current.region?.identifier ?? "AU"), landed?.id == w.id else { return }
            // the ones you pay for, else the first two that have it
            let names = got.included.map(\.name)
            let yours = names.filter { n in Services.keys([n]).contains { model.services.mine.contains($0) } }
            let say = Array((yours.isEmpty ? names : yours).prefix(2))
            if !say.isEmpty { withAnimation(.easeOut(duration: 0.2)) { on = "on " + say.joined(separator: " or ") } }
        }
    }

    // MARK: what it stopped on

    /// always takes its room, so nothing jumps when it stops
    private var answer: some View {
        let w = landed ?? reel.first
        let why = landed.flatMap { l in model.snapshot.flatMap { Spin.why($0, l.id) } }
        let said = [why?.text, on].compactMap { $0 }.joined(separator: " · ")
        return VStack(spacing: 0) {
            Text(w.map(Spin.facts) ?? " ").font(.fit(size: 15)).foregroundStyle(K.secondary).lineLimit(1).padding(.top, 4)
            HStack(spacing: 6) {
                if let why { CharacterView(model.snapshot?.person(why.who), size: FaceSize.small) }
                Text(said.isEmpty ? " " : why == nil ? said.prefix(1).uppercased() + String(said.dropFirst()) : said)
                    .font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(minHeight: FaceSize.small)
            .padding(.top, 8)
            // JustWatch's terms: their name wherever a service is
            Text(on == nil ? " " : "Availability from JustWatch").font(K.caption).foregroundStyle(K.tertiary).padding(.top, 3)
            Button {
                guard let l = landed else { return }
                Task { if await model.startNow(known[l.id] ?? l) { model.front = nil } }
            } label: {
                Label("Start " + (w?.kind.verbTo ?? "watch") + "ing", systemImage: "play.fill")
            }
            .buttonStyle(.pill)
            .padding(.top, 12)
            Button("Spin again") { spin() }.buttonStyle(.quiet).frame(height: 44).padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, K.gutter)
    }

    private var howLong: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How long have you got?").font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.secondary)
                .padding(.horizontal, K.gutter)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Spin.Time.allCases, id: \.self) { t in
                        Chip(text: t.label, on: time == t) {
                            guard time != t else { return }
                            Haptics.tap(); time = t; deal()
                        }
                        .disabled(!open.contains(t)).opacity(open.contains(t) ? 1 : 0.4)
                    }
                }
                .padding(.horizontal, K.gutter)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.bottom, 14)
    }

    // MARK: what's on it

    private func pool(_ t: Spin.Time) -> Spin.Pool {
        guard let s = model.snapshot else { return Spin.Pool(works: [], saved: 0) }
        if let only {
            let w = only.reel(s, time: t, today: Stamp.today(), known: known)
            return Spin.Pool(works: w, saved: w.count)
        }
        return Spin.pool(s, popular: model.popular, time: t, today: Stamp.today(), known: known)
    }

    /// shuffles a new reel; whatever it was doing, it stops
    private func deal() {
        let p = pool(time)
        run = nil; grab = nil; landed = nil; on = nil; rest = 0
        reel = Array(p.works.shuffled().prefix(Self.most))
        line = only == nil ? p.line : "\(p.works.count) that two or more of you want"
        look()
    }

    private func look() { open = Set(Spin.Time.allCases.filter { !pool($0).works.isEmpty }) }

    private func start() async {
        guard reel.isEmpty else { return }
        deal()
        if model.launch.screen == .spinlanded {
            Task { @MainActor in try? await Task.sleep(for: .seconds(0.3)); spin(to: "film:2") }
        }
        let had = model.popular.count
        if only == nil { await model.loadPopular() }
        // popular titles came after it opened: only a reel nobody's touched is dealt again
        if model.popular.count != had, run == nil, grab == nil, landed == nil { deal() } else { look() }
        // films saved without their length, looked up so they can answer "how long"
        for w in pool(.any).works.filter({ $0.kind == .film && ($0.length ?? 0) == 0 }).prefix(12) {
            guard !Task.isCancelled else { return }
            let full = await model.catalog.detail(w)
            if (full.length ?? 0) > 0 { known[w.id] = full; if landed?.id == w.id { landed = full } }
        }
        look()
    }
}
