import Foundation

/// What you subscribe to, and where your Up next streams on it (SERVICES, svcKey, svcFill
/// and arrivedHTML in index.html). Matched loosely by the name JustWatch gives a service,
/// since "Disney Plus" and "Disney+" are the same thing to anyone holding a remote.
public enum Services {
    public static let all: [(key: String, name: String)] = [
        ("netflix", "Netflix"), ("disney", "Disney+"), ("prime", "Prime Video"), ("apple", "Apple TV+"), ("max", "HBO Max"),
        ("paramount", "Paramount+"), ("hulu", "Hulu"), ("peacock", "Peacock"), ("stan", "Stan"), ("binge", "Binge"),
        ("now", "NOW"), ("iplayer", "BBC iPlayer"), ("crave", "Crave"), ("mubi", "MUBI"), ("criterion", "Criterion"),
    ]

    public static func name(_ key: String) -> String { all.first { $0.key == key }?.name ?? key }

    /// a provider's name as one of ours, or nil (add-on channels never count)
    public static func key(_ provider: String) -> String? {
        let n = provider.lowercased().filter { $0.isLetter || $0.isNumber }
        if n.hasSuffix("channel") { return nil }
        for (k, _) in all {
            let hit: Bool
            switch k {
            case "prime": hit = n.contains("amazonprime") || n.contains("primevideo")
            case "max": hit = n.hasPrefix("max") || n.hasPrefix("hbomax")
            case "now": hit = ["now", "nowtv", "nowcinema", "nowentertainment", "nowtvcinema", "nowtventertainment"].contains(n)
            default: hit = n.contains(k)
            }
            if hit { return k }
        }
        return nil
    }

    /// the services a title is included with, as our keys, once each
    public static func keys(_ providers: [String]) -> [String] {
        var out: [String] = []
        for p in providers { if let k = key(p), !out.contains(k) { out.append(k) } }
        return out
    }

    /// what's newly on one of yours since the last look; nothing on a first look, since
    /// then there's no before to compare with
    public static func arrived(before: [String]?, now: [String], mine: [String]) -> [String] {
        guard let before else { return [] }
        return now.filter { !before.contains($0) && mine.contains($0) }
    }

    /// one news line: "Thief is now on Netflix"
    public static func line(_ title: String, _ key: String) -> String { "\(title) is now on \(name(key))" }
}
