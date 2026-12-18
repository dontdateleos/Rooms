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
