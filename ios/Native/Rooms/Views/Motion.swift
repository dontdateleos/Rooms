import SwiftUI
import UIKit
import RoomsKit

// The web app's motion, moved over: the same keyframes (index.html's @keyframes), played by
// one small engine. A move is a list of poses at points through it; `Play` eases between them
// as its clock runs. Each clock only ever counts up (0 → 1 → 2 …), one whole number per play,
// so a move can be played again just by adding one. Under Reduce Motion none of it runs.

struct Pose {
    var sx = 1.0, sy = 1.0
    /// how far it moves, in `unit`s (a fraction of the character for characters, points elsewhere)
    var dx = 0.0, dy = 0.0
    var rot = 0.0
    var o = 1.0
    init(s: Double? = nil, sx: Double = 1, sy: Double = 1, dx: Double = 0, dy: Double = 0, rot: Double = 0, o: Double = 1) {
        self.sx = s ?? sx; self.sy = s ?? sy; self.dx = dx; self.dy = dy; self.rot = rot; self.o = o
    }
}

typealias Frames = [(Double, Pose)]

enum Moves {
    // the characters' eyes: shut and open, or twice
    static let blink: Frames = [(0, Pose()), (0.4, Pose(sy: 0.1)), (0.6, Pose(sy: 0.1)), (1, Pose())]
    static let blink2: Frames = [(0, Pose()), (0.2, Pose(sy: 0.1)), (0.32, Pose(sy: 0.1)), (0.5, Pose()),
                                 (0.7, Pose(sy: 0.1)), (0.82, Pose(sy: 0.1)), (1, Pose())]

    // the app around them
    static let starIn: Frames = [(0, Pose(s: 0.35, rot: -20, o: 0)), (1, Pose())]
    static let starLand: Frames = [(0, Pose(s: 0.5, rot: -26)), (0.55, Pose(s: 1.14, rot: 4)), (1, Pose())]
    static let tabPop: Frames = [(0, Pose(s: 0.92)), (0.55, Pose(s: 1.05)), (1, Pose())]
    static let tabAgain: Frames = [(0, Pose()), (0.35, Pose(s: 0.86, rot: -14)), (0.7, Pose(s: 1.08, rot: 6)), (1, Pose())]
    static let tabPlus: Frames = [(0, Pose(s: 0, dy: 6, o: 0)), (0.18, Pose(s: 1.1, dy: -6)), (0.3, Pose(dy: -8)),
                                  (0.72, Pose(dy: -8)), (1, Pose(s: 0.9, dy: -18, o: 0))]
    static let squish: Frames = [(0, Pose(s: 0.6)), (0.4, Pose(sx: 1.1, sy: 0.86)), (0.68, Pose(sx: 0.96, sy: 1.05)), (1, Pose())]
    static let heartPop: Frames = [(0, Pose()), (0.28, Pose(s: 0.82)), (0.62, Pose(s: 1.3)), (1, Pose())]
    static let slam: Frames = [(0, Pose(s: 1.3, dy: -46, o: 0)), (0.55, Pose(s: 0.99, dy: 1)), (1, Pose())]
    static let rise12: Frames = [(0, Pose(s: 0.985, dy: 12, o: 0)), (1, Pose())]
    static let dealIn: Frames = [(0, Pose(s: 0.94, dy: 16, o: 0)), (0.7, Pose(s: 1.01, dy: -1)), (1, Pose())]
    static let chipPop: Frames = [(0, Pose()), (0.4, Pose(s: 1.1)), (0.7, Pose(s: 0.97)), (1, Pose())]

    /// where a move is at `t`: 0 is its start, every whole number after that its end
    static func at(_ f: Frames, _ t: Double) -> Pose {
        guard let first = f.first, let last = f.last else { return Pose() }
        let x: Double = t <= 0 ? 0 : (t - t.rounded(.down) == 0 ? 1 : t - t.rounded(.down))
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        var i = 1
        while i < f.count && f[i].0 < x { i += 1 }
        let (t0, a) = f[i - 1], (t1, b) = f[i]
        var u = t1 > t0 ? (x - t0) / (t1 - t0) : 1
        u = u * u * (3 - 2 * u)  // eased in and out between poses, as the web's curves are
        func mix(_ p: Double, _ q: Double) -> Double { p + (q - p) * u }
        return Pose(sx: mix(a.sx, b.sx), sy: mix(a.sy, b.sy), dx: mix(a.dx, b.dx), dy: mix(a.dy, b.dy),
                    rot: mix(a.rot, b.rot), o: mix(a.o, b.o))
    }
}

/// plays `frames` as `t` runs
struct Play: ViewModifier, Animatable {
    var t: Double
    var frames: Frames
    var unit: CGFloat = 1
    var anchor: UnitPoint = .center

    var animatableData: Double {
        get { t }
        set { t = newValue }
    }

    func body(content: Content) -> some View {
        let p = Moves.at(frames, t)
        content
            .scaleEffect(x: max(p.sx, 0.001), y: max(p.sy, 0.001), anchor: anchor)
            .rotationEffect(.degrees(p.rot), anchor: anchor)
            .offset(x: p.dx * unit, y: p.dy * unit)
            .opacity(p.o)
    }
}

/// plays once, the first time it shows (a headline slamming in, stars popping up)
struct Intro: ViewModifier {
    var frames: Frames
    var duration: Double
    var delay: Double = 0
    var unit: CGFloat = 1
    var anchor: UnitPoint = .center
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var t = 0.0

    func body(content: Content) -> some View {
        content
            .modifier(Play(t: t, frames: frames, unit: unit, anchor: anchor))
            .onAppear {
                guard t == 0 else { return }
                if calm { t = 1; return }
                withAnimation(.linear(duration: duration).delay(delay)) { t = 1 }
            }
    }
}

/// plays each time `on` turns true (a star you've just filled lands)
struct Land: ViewModifier {
    var on: Bool
    var frames: Frames = Moves.starLand
    var duration: Double = 0.4
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var t = 1.0

    func body(content: Content) -> some View {
        content
            .modifier(Play(t: t, frames: frames))
            .onChange(of: on) { was, now in
                guard now, !was, !calm else { return }
                withAnimation(.linear(duration: duration)) { t += 1 }
            }
    }
}

extension View {
    /// a row or tile dealing in, a beat after the one before it (dealIn and rowIn in index.html)
    func dealIn(_ i: Int) -> some View {
        modifier(Intro(frames: Moves.dealIn, duration: 0.42, delay: 0.04 + Double(min(i, 12)) * 0.035))
    }
}

/// a number counting up to itself as it shows (numIn in index.html)
struct CountUp: View, Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View { Text("\(Int(value.rounded()))") }
}

struct CountTo: View {
    var n: Int
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shown = 0.0
    var body: some View {
        CountUp(value: shown)
            .onAppear {
                guard shown == 0 else { return }
                if calm { shown = Double(n) } else { withAnimation(.easeOut(duration: 0.8).delay(0.15)) { shown = Double(n) } }
            }
            .onChange(of: n) { _, v in withAnimation(.easeOut(duration: 0.4)) { shown = Double(v) } }
            .accessibilityLabel("\(n)")
    }
}

/// an Up next tile wobbling while you move things about (jiggle in index.html)
/// the tilt comes from a clock rather than a repeating animation: a repeating animation
/// carried on after editing ended, so the posters kept shaking. Paused, it sits at zero.
struct Jiggle: ViewModifier {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    private let phase = Double.random(in: 0..<(2 * .pi))
    func body(content: Content) -> some View {
        let moving = on && !calm
        TimelineView(.animation(paused: !moving)) { t in
            let a = moving ? sin(t.date.timeIntervalSinceReferenceDate * 2 * .pi / 0.26 + phase) * 1.4 : 0
            content.rotationEffect(.degrees(a))
        }
    }
}

// MARK: the characters, alive

/// What a character does when something happens to it. Only its eyes move now: the heads
/// themselves stay still (the owner asked for small life, not bouncing).
enum Move: CaseIterable {
    case hop, wig, sq, peek, boing, shake
}

/// one character's eyes: a blink clock, and where they're looking (-1 left, 0 ahead, 1 right)
@MainActor @Observable final class Mover {
    var blinkT = 0.0
    var twice = false
    var look = 0.0
    private var back: Task<Void, Never>?

    func play(_ m: Move) {
        switch m {
        case .boing: blink(twice: true)
        case .hop, .sq: blink(twice: false)
        case .wig, .peek: glance()
        case .shake: shake()
        }
    }

    func blink(twice: Bool) {
        self.twice = twice
        withAnimation(.linear(duration: twice ? 0.5 : 0.22)) { blinkT += 1 }
    }

    /// a look to one side, a beat, then back
    func glance() {
        let side: Double = look == 0 ? (Bool.random() ? 1 : -1) : -look
        withAnimation(.easeOut(duration: 0.16)) { look = side }
        settle(after: .milliseconds(Int.random(in: 900...1500)))
    }

    /// a quick no: left, right, ahead
    func shake() {
        back?.cancel()
        back = Task { @MainActor [weak self] in
            for side in [-1.0, 1, -1] {
                withAnimation(.easeInOut(duration: 0.12)) { self?.look = side }
                try? await Task.sleep(for: .milliseconds(130))
            }
            withAnimation(.easeInOut(duration: 0.2)) { self?.look = 0 }
        }
    }

    private func settle(after d: Duration) {
        back?.cancel()
        back = Task { @MainActor [weak self] in
            try? await Task.sleep(for: d)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.24)) { self?.look = 0 }
        }
    }
}

/// Every 0.9s: maybe one of the characters on screen blinks (now and then twice), and once in
/// a while one glances aside. Nothing else moves. Never while the app's in the background, and
/// not at all under Reduce Motion.
@MainActor final class Life {
    static let shared = Life()
    /// CI's screenshots want everyone still
    var still = false
    private var movers: [ObjectIdentifier: Mover] = [:]
    private var timer: Timer?

    func add(_ m: Mover) {
        movers[ObjectIdentifier(m)] = m
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.9, repeats: true) { _ in
            MainActor.assumeIsolated { Life.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func drop(_ m: Mover) { movers.removeValue(forKey: ObjectIdentifier(m)) }

    private func tick() {
        guard !still, !movers.isEmpty, !UIAccessibility.isReduceMotionEnabled,
              UIApplication.shared.applicationState == .active else { return }
        let all = Array(movers.values)
        if Double.random(in: 0..<1) < 0.45 { all.randomElement()?.blink(twice: Double.random(in: 0..<1) < 0.15) }
        if Double.random(in: 0..<1) < 0.1 { all.randomElement()?.glance() }
    }
}

/// the lid coming down over both eyes, and the little curve of a shut eye as it closes, drawn
/// in the picture's own frame (90 wide, set 5 in and 10 down on the tile's 100 grid)
struct Lids: View, Animatable {
    var eyes: Eyes
    var k: CGFloat
    var t: Double
    var twice: Bool

    var animatableData: Double {
        get { t }
        set { t = newValue }
    }

    private static let once: Frames = [(0, Pose(sy: 0, o: 0)), (0.3, Pose(sy: 0.75, o: 0)), (0.4, Pose(sy: 1, o: 1)),
                                       (0.6, Pose(sy: 1, o: 1)), (0.7, Pose(sy: 0.75, o: 0)), (1, Pose(sy: 0, o: 0))]
    private static let double: Frames = [(0, Pose(sy: 0, o: 0)), (0.15, Pose(sy: 1, o: 1)), (0.22, Pose(sy: 1, o: 1)),
                                         (0.4, Pose(sy: 0, o: 0)), (0.62, Pose(sy: 1, o: 1)), (0.72, Pose(sy: 1, o: 1)), (1, Pose(sy: 0, o: 0))]

    var body: some View {
        let p = Moves.at(twice ? Self.double : Self.once, t)
        if p.sy > 0.01 {
            let lid = Color(hexString: eyes.lid), eye = Color(hexString: eyes.eye)
            let top = eyes.spots.map { $0.y - $0.ry * 1.14 }.min() ?? 50
            ZStack(alignment: .topLeading) {
                ForEach(Array(eyes.spots.enumerated()), id: \.offset) { _, e in
                    Ellipse()
                        .fill(EllipticalGradient(stops: [.init(color: lid, location: 0.8), .init(color: lid.opacity(0), location: 1)],
                                                 center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                        .frame(width: e.rx * 2.36 * k, height: e.ry * 2.28 * k)
                        .position(x: (e.x - 5) * k, y: (e.y - 10) * k)
                }
            }
            .frame(width: 90 * k, height: 90 * k, alignment: .topLeading)
            .scaleEffect(x: 1, y: p.sy, anchor: UnitPoint(x: 0.5, y: (top - 10) / 90))
            .overlay {
                Path { path in
                    for e in eyes.spots {
                        let y = (e.y - 10 + e.ry * 0.05) * k
                        path.move(to: CGPoint(x: (e.x - 5 - e.rx * 0.62) * k, y: y))
                        path.addQuadCurve(to: CGPoint(x: (e.x - 5 + e.rx * 0.62) * k, y: y),
                                          control: CGPoint(x: (e.x - 5) * k, y: (e.y - 10 + e.ry * 0.5) * k))
                    }
                }
                .stroke(eye, style: StrokeStyle(lineWidth: (eyes.spots.first?.rx ?? 4) * 0.34 * k, lineCap: .round))
                .opacity(p.o)
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: a heart's burst

/// a ring and a handful of small hearts flying out from a heart you've just tapped
struct HeartBurst: View, Animatable {
    var t: Double
    var colour: Color

    var animatableData: Double {
        get { t }
        set { t = newValue }
    }

    var body: some View {
        let f = t - t.rounded(.down)
        if t > 1, f > 0 {
            let out = 1 - (1 - f) * (1 - f)
            ZStack {
                Circle().stroke(colour.opacity(0.45 * (1 - f)), lineWidth: 3)
                    .frame(width: 22, height: 22)
                    .scaleEffect(0.5 + 1.3 * out)
                ForEach(0..<6, id: \.self) { i in
                    let a = Double(i) / 6 * 2 * .pi - .pi / 2
                    Image(systemName: "heart.fill").font(.system(size: 8 + CGFloat(i % 2) * 2, weight: .bold))
                        .foregroundStyle(colour)
                        .scaleEffect(0.6 + 0.4 * out)
                        .offset(x: cos(a) * 24 * out, y: sin(a) * 24 * out - 6 * f)
                        .opacity(1 - f * f)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: a poster opening into its page

private struct ZoomSpaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    /// where posters on the tabs are found from, so a title page can grow out of the one you tapped
    var zoomSpace: Namespace.ID? {
        get { self[ZoomSpaceKey.self] }
        set { self[ZoomSpaceKey.self] = newValue }
    }
}

/// marks a poster as the one its title page zooms out of (iOS 18 and later)
struct ZoomSource: ViewModifier {
    var id: String?
    @Environment(\.zoomSpace) private var ns
    func body(content: Content) -> some View {
        if let ns, let id {
            if #available(iOS 18, *) { content.matchedTransitionSource(id: id, in: ns) } else { content }
        } else {
            content
        }
    }
}

/// the page side: grows out of its poster, and shrinks back into it when it goes
struct ZoomIn: ViewModifier {
    var id: String?
    var ns: Namespace.ID
    func body(content: Content) -> some View {
        if let id {
            if #available(iOS 18, *) { content.navigationTransition(.zoom(sourceID: id, in: ns)) } else { content }
        } else {
            content
        }
    }
}

// MARK: posters drifting

/// a poster in the Feed drifting up a couple of points and back, each on its own beat, three
/// times and then still (liveFloat in index.html)
struct Drift: ViewModifier {
    var seed: String
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var up = false
    func body(content: Content) -> some View {
        content
            .offset(y: up ? -2 : 0)
            .onAppear {
                guard !calm, !Life.shared.still else { return }
                let beat = [3.6, 4.05, 3.3][abs(seed.hashValue) % 3]
                withAnimation(.easeInOut(duration: beat).repeatCount(6, autoreverses: true).delay(Double(abs(seed.hashValue) % 10) / 10)) { up = true }
            }
    }
}

// MARK: empty places

/// two z's floating up off a sleeping character, one after the other (doorZ, zzFloat)
struct Zs: View, Animatable {
    var t: Double
    var animatableData: Double {
        get { t }
        set { t = newValue }
    }
    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                let f: Double = (t + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                let size: CGFloat = i == 0 ? 11 : 15
                let fade: Double = f < 0.15 ? f / 0.15 : 1 - (f - 0.15) / 0.85
                Text("z").font(Font.system(size: size, weight: .heavy, design: .rounded))
                    .foregroundStyle(K.secondary)
                    .offset(x: CGFloat(10 * f) + CGFloat(i * 4), y: CGFloat(-22 * f))
                    .opacity(fade)
            }
        }
        .allowsHitTesting(false)
    }
}

/// your character, dozing where there's nothing yet: z's float off it, and now and
/// then it glances about to see if anything's come (the empty door in index.html)
struct EmptyFace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var size: CGFloat = FaceSize.card
    @State private var zT = 0.0
    @State private var cue = 0

    var body: some View {
        CharacterView(model.me, size: size, cue: cue, cueMove: .peek, poke: true)
            .overlay(alignment: .topTrailing) { if !calm { Zs(t: zT).offset(x: 4, y: size * 0.1) } }
            .task {
                guard !calm, !Life.shared.still else { return }
                withAnimation(.linear(duration: 3.2).repeatForever(autoreverses: false)) { zT = 1 }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(4.5))
                    cue += 1
                }
            }
            .accessibilityHidden(true)
    }
}

/// the bottom of the Feed: your character pops up and waves, you're all caught up (endUp, guyWave)
struct CaughtUp: View {
    @Environment(AppModel.self) private var model
    @State private var cue = 0
    var body: some View {
        VStack(spacing: 8) {
            CharacterView(model.me, size: FaceSize.card, cue: cue, cueMove: .wig, poke: true)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(K.onOrange)
                        .frame(width: 22, height: 22).background(Circle().fill(K.orange))
                        .overlay(Circle().strokeBorder(K.ground, lineWidth: 2.5))
                        .modifier(Land(on: cue > 0, frames: Moves.chipPop))
                        .offset(x: 10, y: -4)
                }
            Text("You're all caught up").font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .task {
            try? await Task.sleep(for: .milliseconds(900))
            cue += 1
        }
    }
}

// MARK: pulling down to refresh

@MainActor @Observable final class Pull {
    var by: CGFloat = 0
    var busy = false
    /// where the top sits at rest, taken from the first reading
    var rest: CGFloat?
}

struct PullKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// your head in the gap as you pull a tab down: it rises out of the top, filling with its ink
/// from the bottom as you pull; a little hop when you've pulled far enough, and it bobs while
/// the tab reloads
struct PullFace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var pull: Pull
    @State private var ready = false
    @State private var bob = false
    private let far: CGFloat = 70

    var body: some View {
        let shown = pull.busy ? max(pull.by, 56) : pull.by
        let fill = pull.busy ? 1 : min(1, shown / far)
        let me = Blob(profileId: model.me?.id, handle: model.me?.handle, avatar: model.me?.avatar)
        if shown > 6 {
            ZStack {
                CharacterView(character: me, size: FaceSize.card).opacity(0.3)
                CharacterView(character: me, size: FaceSize.card)
                    .mask(alignment: .bottom) { Rectangle().frame(height: FaceSize.card * fill) }
            }
            .frame(width: FaceSize.card, height: FaceSize.card)
            .offset(y: (1 - min(1, shown / far)) * 14 + (bob ? -6 : 0))
            .frame(height: shown, alignment: .bottom)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .onChange(of: pull.by >= far) { _, now in
                if now && !ready { ready = true; Haptics.tap() }
                if !now && !pull.busy { ready = false }
            }
            .task(id: pull.busy) {
                guard pull.busy else { ready = false; bob = false; return }
                guard !calm else { return }
                withAnimation(.easeInOut(duration: 0.32).repeatForever(autoreverses: true)) { bob = true }
            }
        }
    }
}

/// what stands in for a spinner: three heads, overlapping a little, bobbing in turn like someone
/// typing. Still under Reduce Motion
struct HeadsLoading: View {
    var size: CGFloat = FaceSize.row
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var t = 0
    static let three = [Blob.of(head: 1, ink: 0), Blob.of(head: 2, ink: 1), Blob.of(head: 7, ink: 2)]

    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(Self.three.indices, id: \.self) { i in
                CharacterView(character: Self.three[i], size: size)
                    .printed()
                    .offset(y: !calm && t % 3 == i ? -size * 0.24 : 0)
            }
        }
        .compositingGroup()
        .padding(.top, size * 0.24)
        .task {
            guard !calm else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.easeInOut(duration: 0.2)) { t += 1 }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}

/// search at work: your head looks one way, then the other, until something comes back
struct LookingFace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var cue = 0
    var body: some View {
        VStack(spacing: 8) {
            CharacterView(model.me, size: FaceSize.card, cue: cue, cueMove: .peek)
            Text("Looking…").font(K.sub).foregroundStyle(K.secondary)
        }
        .task {
            guard !calm else { return }
            while !Task.isCancelled {
                cue += 1
                try? await Task.sleep(for: .milliseconds(1100))
            }
        }
    }
}

/// CI's shot of the three waits side by side: the page, the pull (half way, then reloading), search
struct LoadingGallery: View {
    @State private var half = Pull()
    @State private var busy = Pull()
    var body: some View {
        VStack(spacing: 60) {
            HeadsLoading()
            PullFace(pull: half)
            PullFace(pull: busy)
            LookingFace()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { half.by = 40; busy.busy = true }
    }
}
