import Foundation

/// Scores are half stars stored as 1...10; 10 is five stars. The pillars look writes them
/// as 4½★, never 4.5★ (starNum in index.html).
public enum Score {
    /// "4½", "½", "5", "0"
    public static func stars(_ score: Int) -> String {
        let s = max(0, score)
        let whole = s / 2, half = s % 2 == 1
        if half { return (whole == 0 ? "" : String(whole)) + "½" }
        return String(whole)
    }

    /// "4½★"
    public static func label(_ score: Int) -> String { stars(score) + "★" }

    /// a drag across the stars, 0...1 of the way along, as a score: half stars, never below ½
    public static func fromFraction(_ f: Double) -> Int {
        let v = Int((min(max(f, 0), 1) * 10).rounded(.up))
        return min(10, max(1, v))
    }

    /// the five stars a score fills: 1 full, 0.5 half, 0 empty
    public static func fill(_ score: Int) -> [Double] {
        (0..<5).map { i in
            let left = score - i * 2
            return left >= 2 ? 1 : left == 1 ? 0.5 : 0
        }
    }

    /// two scores' closeness, the way "how close" reads on For you: 0 is the same score
    public static func gap(_ a: Int, _ b: Int) -> Int { abs(a - b) }
}
