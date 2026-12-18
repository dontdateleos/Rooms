import Foundation

/// The bubbles on the log sheet: a short question and a handful of reasons that follow your
/// stars, so a 1★ never asks what you loved. You can pick as many as you like. Drawn from
/// what reviews and drop-off surveys keep coming back to: the acting, story and ending when
/// people love something; pacing, length, flat characters and predictability when they don't;
/// a show that lost its way ("jumped the shark"); bugs and grind for games; a book you
/// couldn't finish. Half stars take the band below (4½ is "loved it", 5 is a favourite).
public enum Reasons {
    /// 1 (hated it) to 5 (a favourite), from a 1–10 score
    public static func band(_ score: Int) -> Int { min(5, max(1, score / 2)) }

    public static func question(_ score: Int) -> String {
        switch band(score) {
        case 5: "Why it's a favourite"
        case 4: "What made it?"
        case 3: "What worked, what didn't?"
        case 2: "What let it down?"
        default: "What went wrong?"
        }
    }

    public static func of(_ score: Int, kind: Kind) -> [String] {
        let b = band(score)
        switch kind {
        case .film:
            return [
                ["boring", "made no sense", "walked out", "annoying", "waste of time", "hated it"],
                ["dragged", "predictable", "flat characters", "the ending", "overhyped", "not for me"],
                ["fun enough", "slow start", "too long", "great idea, messy", "the acting", "worth one watch"],
                ["the acting", "the story", "how it looked", "the music", "great lines", "kept me hooked", "surprised me"],
                ["all-time favourite", "stuck with me", "the ending", "the acting", "rewatching this", "perfect"],
            ][b - 1]
        case .tv:
            return [
                ["boring", "gave up on it", "made no sense", "annoying", "waste of time", "hated it"],
                ["jumped the shark", "dragged", "lost me", "predictable", "the ending", "overhyped"],
                ["slow start", "filler episodes", "uneven", "better early on", "fun enough", "worth finishing"],
                ["the characters", "kept me hooked", "the acting", "great lines", "better each season", "binged it"],
                ["all-time favourite", "binged it", "the characters", "the ending", "never a bad episode", "rewatching this"],
            ][b - 1]
        case .book:
            return [
                ["boring", "didn't finish", "made no sense", "badly written", "waste of time", "hated it"],
                ["slow", "flat characters", "predictable", "the ending", "overhyped", "not for me"],
                ["slow start", "the middle dragged", "too long", "great idea, messy", "the writing", "worth one read"],
                ["the characters", "the writing", "the world", "the ideas", "great lines", "couldn't put it down"],
                ["all-time favourite", "stuck with me", "the writing", "couldn't put it down", "the ending", "rereading this"],
            ][b - 1]
        case .game:
            return [
                ["broken", "boring", "dropped it", "frustrating", "waste of money", "hated it"],
                ["repetitive", "buggy", "clunky controls", "too grindy", "the story", "not for me"],
                ["fun enough", "too grindy", "too long", "rough edges", "great idea, messy", "worth one play"],
                ["how it plays", "the world", "the story", "the music", "the levels", "couldn't stop playing"],
                ["all-time favourite", "how it plays", "the world", "couldn't stop playing", "replaying this", "perfect"],
            ][b - 1]
        }
    }
}

extension Reasons {
    public static let shark = "jumped the shark"

    /// your people's picks for one thing, most said first, then A to Z (people keep "person:")
    public static func tally(_ entries: [Entry]) -> [(key: String, n: Int)] {
        var n: [String: Int] = [:]
        for e in entries { for k in Set(e.loved ?? []) { n[k, default: 0] += 1 } }
        return n.map { (key: $0.key, n: $0.value) }.sorted { $0.n != $1.n ? $0.n > $1.n : $0.key < $1.key }
    }

    /// a list with the two reasons you pick most (twice or more) moved to the front: those are
    /// `usual`, and get a dot. Nothing is dropped
    public static func ordered(_ list: [String], mine: [Entry]) -> (list: [String], usual: Set<String>) {
        var n: [String: Int] = [:]
        for e in mine { for k in Set(e.loved ?? []) where list.contains(k) { n[k, default: 0] += 1 } }
        let usual = list.filter { (n[$0] ?? 0) >= 2 }
            .sorted { (n[$0] ?? 0) != (n[$1] ?? 0) ? (n[$0] ?? 0) > (n[$1] ?? 0) : list.firstIndex(of: $0)! < list.firstIndex(of: $1)! }
            .prefix(2)
        return (Array(usual) + list.filter { !usual.contains($0) }, Set(usual))
    }

    /// rating a season well below the best earlier season you logged of the same show: which
    /// season that was and what you gave it (so "jumped the shark" can come already picked)
    public static func sharkNudge(workId: String, score: Int, mine: [Entry]) -> (season: Int, score: Int)? {
        guard let p = PartID(workId), !p.isEpisode, score > 0 else { return nil }
        let best = mine.compactMap { e -> (Int, Int)? in
            guard let q = PartID(e.workId), !q.isEpisode, q.show == p.show, q.season < p.season else { return nil }
            return (q.season, e.score)
        }.max { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 > $1.0 }
        guard let best, best.1 - score >= Review.sharkDrop else { return nil }
        return (best.0, best.1)
    }
}
