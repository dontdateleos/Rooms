import Foundation

/// Tonight's reel: a random one from your Up next, for the nights you can't decide. What it
/// stops on is chosen before the covers move, so how hard you flick makes no difference.
public enum Spin {
    /// "How long have you got?"
    public enum Time: String, CaseIterable, Sendable {
        case any, short, two, long
        public var label: String {
            switch self { case .any: "Any"; case .short: "Under 1½ h"; case .two: "2 h"; case .long: "All night" }
        }
    }

    /// Only a film has a running time, so only films can promise to fit one. All night is a long
    /// film, or a show, book or game to sink into. A film whose length we don't know fits none.
    public static func fits(_ w: Work, _ t: Time) -> Bool {
        let n = w.length ?? 0
        switch t {
        case .any: return true
        case .short: return w.kind == .film && n > 0 && n < 90
        case .two: return w.kind == .film && n > 0 && n <= 120
        case .long: return w.kind != .film || n > 120
        }
    }

    public struct Pool: Equatable, Sendable {
        public var works: [Work]
        /// how many of them are yours; the rest are popular titles filling it out
        public var saved: Int
        public init(works: [Work], saved: Int) { self.works = works; self.saved = saved }
        /// "6 from your Up next", "2 from your Up next, 4 popular", "4 popular this week"
        public var line: String {
            let more = works.count - saved
            if saved == 0 { return more == 0 ? "" : "\(more) popular this week" }
            return "\(saved) from your Up next" + (more > 0 ? ", \(more) popular" : "")
        }
    }

    /// this many of yours is enough of a reel on its own; fewer, and popular titles make it `full`
    static let enough = 4, full = 6

    /// Up next that's out, not logged and not on the go; `known` has fuller copies of some
    public static func pool(_ s: Snapshot, popular: [Work] = [], time: Time = .any, today: String, known: [String: Work] = [:]) -> Pool {
        func free(_ w: Work) -> Bool {
            !PartID.isPart(w.id) && !s.logged(w.id) && s.myNow(w.id) == nil && !((w.release ?? "") > today) && fits(w, time)
        }
        var seen = Set<String>()
        let mine = Library.arranged(s).compactMap { i in known[i.workId] ?? i.work ?? s.work(i.workId) }
            .filter { free($0) && seen.insert($0.id).inserted }
        guard mine.count < enough else { return Pool(works: mine, saved: mine.count) }
        let queued = Set(s.upNext.map(\.workId))
        let more = popular.map { known[$0.id] ?? $0 }
            .filter { !queued.contains($0.id) && free($0) && seen.insert($0.id).inserted }
            .prefix(full - mine.count)
        return Pool(works: mine + more, saved: mine.count)
    }

    /// which of `count` it stops on: any of them, evenly, but never the one it stopped on last
    public static func next(count: Int, last: Int?, roll: (Int) -> Int = { Int.random(in: 0..<$0) }) -> Int {
        guard count > 1 else { return 0 }
        guard let last, (0..<count).contains(last) else { return roll(count) }
        let r = roll(count - 1)
        return r >= last ? r + 1 : r
    }

    /// where the reel comes to rest: the first `target` at least `least` covers on, whichever way it's going
    public static func stop(from: Int, on target: Int, count: Int, forward: Bool, least: Int = 18) -> Int {
        guard count > 0 else { return from }
        let step = forward ? 1 : -1
        var p = from + step * least
        while place(p, of: count) != target { p += step }
        return p
    }

    /// which of `count` sits at a place along the reel, which runs on both ways for good
    public static func place(_ p: Int, of count: Int) -> Int { ((p % count) + count) % count }

    /// "mo gave it 4★", from whoever liked it most, if anyone gave it three and a half or more
    public static func why(_ s: Snapshot, _ id: String) -> (who: String, text: String)? {
        guard let best = Tonight.best(Tonight.latest(s)[id] ?? []), best.tasteScore >= 7 else { return nil }
        return (best.userId, "\(s.person(best.userId)?.handle ?? "A friend") gave it \(Score.label(best.score))")
    }

    /// "Film · 2023 · 1 h 46 min"
    public static func facts(_ w: Work) -> String {
        var bits = [w.kind.label]
        if let y = w.year, !y.isEmpty { bits.append(y) }
        if w.kind == .film, let n = w.length, n > 0 {
            bits.append(n < 60 ? "\(n) min" : n % 60 == 0 ? "\(n / 60) h" : "\(n / 60) h \(n % 60) min")
        }
        return bits.joined(separator: " · ")
    }
}
