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
    // the characters (CHARACTERS, ALIVE in index.html)
    static let inflate: Frames = [(0, Pose(s: 0.15, o: 0)), (0.15, Pose(s: 0.35)), (0.45, Pose(sx: 0.7, sy: 0.62)),
                                  (0.6, Pose(sx: 1.1, sy: 1.06)), (0.78, Pose(sx: 0.97, sy: 1.02)), (1, Pose())]
    static let rise: Frames = [(0, Pose(sx: 0.8, sy: 0.5, dy: 0.34, o: 0)), (0.12, Pose(sx: 0.82, sy: 0.65, dy: 0.24)),
                               (0.42, Pose(sx: 0.9, sy: 1.12, dy: -0.07)), (0.62, Pose(sx: 1.1, sy: 0.9)),
                               (0.8, Pose(sx: 0.97, sy: 1.04)), (1, Pose())]
    static let breathe: Frames = [(0, Pose()), (0.35, Pose(sx: 1.035, sy: 0.965)), (0.7, Pose(sx: 0.975, sy: 1.035)), (1, Pose())]
    static let give: Frames = [(0, Pose()), (0.58, Pose()), (0.68, Pose(sx: 1.04, sy: 0.93)), (0.84, Pose(sx: 0.99, sy: 1.02)), (1, Pose())]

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
struct Jiggle: ViewModifier {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var tilt = false
    private let phase = Double.random(in: 0..<0.12)
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(on && !calm ? (tilt ? 1.4 : -1.4) : 0))
            .onChange(of: on, initial: true) { _, now in
                guard now, !calm else { tilt = false; return }
                withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true).delay(phase)) { tilt = true }
            }
    }
}

// MARK: the characters, alive

enum Move: CaseIterable {
    case hop, wig, sq, peek, boing, shake
    var frames: Frames {
        switch self {
        case .hop: [(0, Pose()), (0.16, Pose(sx: 1.1, sy: 0.86)), (0.42, Pose(sx: 0.92, sy: 1.1, dy: -0.22)),
                    (0.66, Pose(sx: 1.14, sy: 0.84)), (0.82, Pose(sx: 0.96, sy: 1.05)), (1, Pose())]
        case .wig: [(0, Pose()), (0.15, Pose(rot: -7)), (0.35, Pose(rot: 6)), (0.55, Pose(rot: -4)), (0.75, Pose(rot: 2)), (1, Pose())]
        case .sq: [(0, Pose()), (0.3, Pose(sx: 1.12, sy: 0.78, dy: 0.1)), (0.55, Pose(sx: 0.94, sy: 1.08, dy: -0.03)),
                   (0.75, Pose(sx: 1.03, sy: 0.97)), (1, Pose())]
        case .peek: [(0, Pose()), (0.22, Pose(dx: -0.09, rot: -9)), (0.48, Pose(dx: -0.09, rot: -9)),
                     (0.62, Pose(dx: 0.07, rot: 7)), (0.8, Pose(dx: 0.07, rot: 7)), (1, Pose())]
        case .boing: [(0, Pose()), (0.14, Pose(sx: 1.2, sy: 0.72)), (0.4, Pose(sx: 0.86, sy: 1.18, dy: -0.12)),
                      (0.62, Pose(sx: 1.08, sy: 0.92)), (0.8, Pose(sx: 0.98, sy: 1.03)), (1, Pose())]
        case .shake: [(0, Pose()), (0.2, Pose(dx: -0.1, rot: -6)), (0.5, Pose(dx: 0.09, rot: 5)), (0.8, Pose(dx: -0.04)), (1, Pose())]
        }
    }
    var duration: Double {
        switch self { case .hop: 0.72; case .wig: 1; case .sq: 1.1; case .peek: 1.2; case .boing: 0.75; case .shake: 0.5 }
    }
}

/// one character's clocks: its move, its box giving under it, its blink
@MainActor @Observable final class Mover {
    var move: Move = .hop
    var moveT = 0.0
    var giveT = 0.0
    var blinkT = 0.0
    var twice = false

    func play(_ m: Move) {
        move = m
        withAnimation(.linear(duration: m.duration)) { moveT += 1 }
        if m == .hop || m == .boing { withAnimation(.linear(duration: m == .hop ? 0.72 : 0.6)) { giveT += 1 } }
        if m == .boing { blink(twice: false) }
    }

    func blink(twice: Bool) {
        self.twice = twice
        withAnimation(.linear(duration: twice ? 0.5 : 0.2)) { blinkT += 1 }
    }
}

/// Every 0.9s, as the web app does: a couple of the characters on screen may blink (now and then
/// twice), now and then one hops, and sometimes one wiggles, squishes down or peeks round.
/// Never while the app's in the background, and not at all under Reduce Motion.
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
        for _ in 0..<min(2, all.count) where Double.random(in: 0..<1) < 0.55 {
            all.randomElement()?.blink(twice: Double.random(in: 0..<1) < 0.2)
        }
        if Double.random(in: 0..<1) < 0.16 { all.randomElement()?.play(.hop) }
        if Double.random(in: 0..<1) < 0.3 { all.randomElement()?.play([Move.wig, .sq, .peek].randomElement()!) }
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

/// your character, dozing where there's nothing yet: it bobs, z's float off it, and now and
/// then it peeks about to see if anything's come (the empty door in index.html)
struct EmptyFace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var size: CGFloat = 64
    @State private var bob = false
    @State private var zT = 0.0
    @State private var cue = 0

    var body: some View {
        CharacterView(model.me, size: size, cue: cue, cueMove: .peek, poke: true)
            .offset(y: bob ? -size * 0.04 : 0)
            .overlay(alignment: .topTrailing) { if !calm { Zs(t: zT).offset(x: 4, y: size * 0.1) } }
            .task {
                guard !calm, !Life.shared.still else { return }
                withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { bob = true }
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
            CharacterView(model.me, size: 52, cue: cue, cueMove: .wig, poke: true)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Circle().fill(K.orange))
                        .overlay(Circle().strokeBorder(K.ground, lineWidth: 2.5))
                        .modifier(Land(on: cue > 0, frames: Moves.chipPop))
                        .offset(x: 10, y: -4)
                }
            Text("You're all caught up").font(.system(size: 15, weight: .semibold)).foregroundStyle(K.secondary)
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

/// your character in the gap as you pull a tab down: it rises into it, boings when you've
/// pulled far enough, and hops while the tab reloads (pavHop, ptReady, pavBounce)
struct PullFace: View {
    @Environment(AppModel.self) private var model
    var pull: Pull
    @State private var cue = 0
    @State private var ready = false
    private let far: CGFloat = 70

    var body: some View {
        let shown = pull.busy ? max(pull.by, 56) : pull.by
        if shown > 6 {
            CharacterView(model.me, size: 40, cue: cue, cueMove: ready && !pull.busy ? .boing : .hop)
                .scaleEffect(min(1, 0.4 + 0.6 * shown / far))
                .frame(height: shown, alignment: .center)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .onChange(of: pull.by >= far) { _, now in
                    if now && !ready { ready = true; cue += 1; Haptics.tap() }
                    if !now && !pull.busy { ready = false }
                }
                .task(id: pull.busy) {
                    guard pull.busy else { ready = false; return }
                    while !Task.isCancelled && pull.busy {
                        cue += 1
                        try? await Task.sleep(for: .milliseconds(760))
                    }
                }
        }
    }
}
