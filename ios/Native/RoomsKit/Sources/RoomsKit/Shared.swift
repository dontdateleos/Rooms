import Foundation

/// Something shared to Rooms from another app (takeShare and fromLink in index.html): a
/// link Rooms can read the title from, or the words to search for.
public enum SharedLink {
    public enum Answer: Equatable, Sendable {
        /// a TMDB page names the work outright
        case work(id: String, kind: Kind)
        /// what to search for, and which kind when the link says
        case search(String, kind: Kind?)
    }

    public static func read(url: String, text: String, title: String) -> Answer? {
        let all = [url, text, title].joined(separator: " ")
        guard !all.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if let m = groups(#"themoviedb\.org/(movie|tv)/(\d+)"#, all) {
            let kind: Kind = m[0].lowercased() == "movie" ? .film : .tv
            return .work(id: "\(kind.rawValue):\(m[1])", kind: kind)
        }
        // the rest only say the title in their address
        let slugs: [(String, Kind)] = [(#"letterboxd\.com/(?:[^/\s]+/)?film/([a-z0-9-]+)"#, .film),
                                       (#"goodreads\.com/(?:[a-z]+/)?book/show/\d+[.-]([\w-]+)"#, .book),
                                       (#"store\.steampowered\.com/app/\d+/([\w-]+)"#, .game),
                                       (#"backloggd\.com/games/([\w-]+)"#, .game)]
        for (rx, kind) in slugs {
            guard let m = groups(rx, all) else { continue }
            var words = m[0].replacingOccurrences(of: #"[_-]+"#, with: " ", options: .regularExpression)
            words = words.replacingOccurrences(of: #"\s\d{4}$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            return .search(words, kind: kind)
        }
        // nothing recognisable: whatever words came with it
        let raw = (title.isEmpty ? (text.isEmpty ? url : text) : title)
            .replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        var words: String
        if let q = groups(#"[“"‘']([^”"’']{2,80})[”"’']"#, raw) { words = q[0] }
        else {
            words = raw.replacingOccurrences(of: #"^(watch|check out|i'm watching|read|play)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            words = words.replacingOccurrences(of: #"\s+(on|at)\s+(netflix|prime video|amazon|disney\+?|apple tv\+?|max|hbo max|hulu|stan|binge|paramount\+?|peacock|youtube|steam)\b.*$"#,
                                               with: "", options: [.regularExpression, .caseInsensitive])
        }
        words = String(words.trimmingCharacters(in: .whitespaces).prefix(80))
        return words.isEmpty ? nil : .search(words, kind: nil)
    }

    static func groups(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
}
