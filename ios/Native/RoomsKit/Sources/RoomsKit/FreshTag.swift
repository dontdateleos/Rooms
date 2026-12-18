import Foundation

/// The little orange tag on an Up next cover when something on your list has just become
/// watchable: a show had a new episode in the last week, or a title came out in the last
/// fortnight. Anything still to come keeps its "Soon".
public enum FreshTag {
    public static let episodeDays = 7
    public static let releaseDays = 14

    public static func of(_ w: Work, lastAir: String?, today: String) -> String? {
        if w.kind == .tv, let a = lastAir, let g = days(from: a, to: today), (0...episodeDays).contains(g) { return "New episode" }
        if let r = w.release, let g = days(from: r, to: today), (0...releaseDays).contains(g) { return "Out now" }
        return nil
    }

    /// whole days from one yyyy-MM-dd to another (only the date part of each is read)
    public static func days(from a: String, to b: String) -> Int? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        guard let x = f.date(from: String(a.prefix(10))), let y = f.date(from: String(b.prefix(10))) else { return nil }
        return Int((y.timeIntervalSince(x) / 86400).rounded())
    }
}
