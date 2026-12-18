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
