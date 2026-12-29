import Foundation

// The small rules logging runs on, ported from index.html: what each kind calls things,
// how a show's seasons and episodes are named, how far through something you are, and how
// much people agree.

extension Kind {
    /// the folded "when and how" ticks: (context key, one, the other)
    public var ticks: [(key: String, a: String, b: String)] {
        switch self {
        case .film: [("first", "First watch", "Rewatch"), ("where", "At the cinema", "At home"), ("done", "Finished it", "Walked out")]
        case .tv: [("first", "First watch", "Rewatch"), ("where", "Finished it", "Didn't finish")]
        case .book: [("first", "First read", "Reread"), ("where", "Paper", "Audio"), ("done", "Finished it", "Didn't finish")]
        case .game: [("first", "First play", "Replay"), ("where", "Finished it", "Dropped it")]
        }
    }
    /// "Watching", "Reading", "Playing"
    public var nowVerb: String {
        switch self { case .film, .tv: "Watching"; case .book: "Reading"; case .game: "Playing" }
    }
    /// "watch", "read", "play"
    public var verbTo: String {
        switch self { case .film, .tv: "watch"; case .book: "read"; case .game: "play" }
    }
    /// "Directed by", "Made by", "Written by"
    public var creatorLabel: String {
        switch self { case .film: "Directed by"; case .tv, .game: "Made by"; case .book: "Written by" }
    }
    /// " min", " eps", " pp", " h"
    public var unit: String {
        switch self { case .film: "min"; case .tv: "eps"; case .book: "pp"; case .game: "h" }
    }
    /// where you stopped, as a hint
    public var stopHint: String {
        switch self { case .book: "p. 140, or 30%"; case .tv: "S2 E4"; case .game: "12 hours in, or 40%"; case .film: "50 minutes in" }
    }
}

/// A show is a thing with things inside it: tv:1396 is the show, tv:1396:s4 a season,
/// tv:1396:s4e7 an episode.
public struct PartID: Equatable, Sendable {
    public var show: String
    public var season: Int
    public var episode: Int?

    public init?(_ id: String) {
        // most ids aren't shows, and this is asked of every log you have
        guard id.hasPrefix("tv:"), let m = id.range(of: #"^tv:\d+:s(\d+)(e(\d+))?$"#, options: .regularExpression) else { return nil }
        let s = String(id[m])
        let bits = s.split(separator: ":")
        show = bits.prefix(2).joined(separator: ":")
        let tail = bits[2].dropFirst() // "4e7" or "4"
        let se = tail.split(separator: "e")
        guard let sn = Int(se[0]) else { return nil }
        season = sn
        episode = se.count > 1 ? Int(se[1]) : nil
    }

    public var isEpisode: Bool { episode != nil }
    public var seasonId: String { "\(show):s\(season)" }
    /// "Season 4" or "S4E7"
    public var name: String { episode.map { "S\(season)E\($0)" } ?? "Season \(season)" }
    public static func isPart(_ id: String) -> Bool { PartID(id) != nil }
    /// the show an id belongs to (itself, if it is one)
    public static func showOf(_ id: String) -> String { id.split(separator: ":").prefix(2).joined(separator: ":") }
    /// the parent a part is saved under
    public var parentId: String { isEpisode ? seasonId : show }
}

/// how many episodes each season has, the first season first; 0 where it isn't known
public func seasonLengths(_ seasons: [Work]) -> [Int] {
    var out: [Int] = []
    for w in seasons {
        guard let n = PartID(w.id)?.season, n > 0, n < 200 else { continue }
        while out.count < n { out.append(0) }
        out[n - 1] = max(0, w.length ?? 0)
    }
    return out
}

/// How far through something you are, read from what you said ("S2 E4", "40%", "p. 310 of 496").
public struct Progress: Equatable, Sendable {
    public var season: Int?
    public var episode: Int?
    public var percent: Int?
    public var page: Int?
    public var of: Int?

    /// "S2 E5"
    public var next: String? { season.flatMap { s in episode.map { "S\(s) E\($0 + 1)" } } }

    /// The next one to watch, knowing the show's seasons: past a season's last episode it's the
    /// next season's first, and past the last season there isn't one (nil). With no seasons to
    /// go on it's simply one more
    public func nextUp(in seasons: [Work]) -> String? {
        guard let s = season, let e = episode else { return nil }
        guard let here = seasons.first(where: { PartID($0.id)?.season == s }), let many = here.length, many > 0, e >= many else { return next }
        let after = seasons.contains { PartID($0.id)?.season == s + 1 && ($0.length ?? 0) > 0 }
        return after ? "S\(s + 1) E1" : nil
    }

    public static func of(_ at: String?, work: Work?) -> Progress? {
        let s = (at ?? "").trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        func groups(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        }
        if let g = groups(#"S\s*(\d+)\s*E\s*(\d+)"#) { return Progress(season: Int(g[0]), episode: Int(g[1])) }
        if let g = groups(#"(\d{1,3})\s*%"#), let p = Int(g[0]) { return Progress(percent: min(100, p)) }
        if let g = groups(#"(\d+)\s*(?:of|/)\s*(\d+)"#), let a = Int(g[0]), let b = Int(g[1]), b > 0 {
            return Progress(percent: min(100, Int((Double(a) / Double(b) * 100).rounded())), page: a, of: b)
        }
        if work?.kind == .book, let len = work?.length, len > 0, let g = groups(#"^(?:p(?:age|g|\.)?\s*)?(\d+)$"#), let a = Int(g[0]) {
            return Progress(percent: min(100, Int((Double(a) / Double(len) * 100).rounded())), page: a, of: len)
        }
        return nil
    }
}

public enum Agreement {
    /// how much a set of scores agrees, 0...100 (agreement in index.html); nil under two scores
    public static func of(_ scores: [Int]) -> Int? {
        guard scores.count >= 2 else { return nil }
        let s = scores.sorted()
        let mid = s.count % 2 == 1 ? Double(s[(s.count - 1) / 2]) : Double(s[s.count / 2 - 1] + s[s.count / 2]) / 2
        let mad = s.reduce(0.0) { $0 + abs(Double($1) - mid) } / Double(s.count)
        return max(0, min(100, Int((100 * (1 - mad / 4)).rounded())))
    }

    /// the average of each person's latest score, as stars ("4½"), or nil
    public static func average(_ entries: [Entry]) -> String? {
        var best: [String: Entry] = [:]
        for e in entries where (best[e.userId]?.ratedOn ?? "") < e.ratedOn || best[e.userId] == nil { best[e.userId] = e }
        guard !best.isEmpty else { return nil }
        let mean = Double(best.values.reduce(0) { $0 + $1.score }) / Double(best.count)
        return Score.stars(Int(mean.rounded()))
    }
}

/// What gets written to entries when you log something.
public struct EntryDraft: Codable, Sendable, Equatable {
    public var workId: String
    public var ratedOn: String
    public var score: Int
    public var note: String?
    public var loved: [String]?
    public var context: [String: JSONValue]?
    public var roomOnly: Bool
    /// only sent when it's private, or was
    public var isPrivate: Bool?
    /// the id a new log goes in under, made on the phone: sent twice, it's still one log
    public var id: String?

    public init(workId: String, ratedOn: String, score: Int, note: String? = nil, loved: [String]? = nil,
                context: [String: JSONValue]? = nil, roomOnly: Bool = true, isPrivate: Bool? = nil, id: String? = nil) {
        self.workId = workId; self.ratedOn = ratedOn; self.score = score; self.note = note; self.loved = loved
        self.context = context; self.roomOnly = roomOnly; self.isPrivate = isPrivate; self.id = id
    }

    /// an entry as it'll be once this is saved onto it
    public func on(_ e: Entry) -> Entry {
        var e = e
        let n = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        e.ratedOn = ratedOn; e.score = score; e.note = n?.isEmpty == false ? n : nil
        e.loved = loved?.isEmpty == false ? loved : nil
        e.context = context?.isEmpty == false ? .object(context!) : nil
        e.roomOnly = roomOnly
        if let isPrivate { e.private = isPrivate }
        return e
    }

    /// what a person writes has to pass willNotPost
    public var problem: String? {
        if let n = note, NameFilter.willNotPost(n) { return "That word doesn't go up here. Say it another way." }
        if let l = context?["line"]?.string, NameFilter.willNotPost(l) { return "That word doesn't go up here. Say it another way." }
        if !(1...10).contains(score) { return "Rate it first." }
        return nil
    }
}

/// a note's spoiler: ||hidden|| parts
public enum Spoiler {
    public static func hasOne(_ s: String) -> Bool { s.contains("||") }
    /// the note with the hidden parts shown as plain text
    public static func plain(_ s: String) -> String { s.replacingOccurrences(of: "||", with: "") }
    /// the note split into (text, hidden) runs
    public static func runs(_ s: String) -> [(String, Bool)] {
        let parts = s.components(separatedBy: "||")
        return parts.enumerated().compactMap { i, p in p.isEmpty ? nil : (p, i % 2 == 1) }
    }
    /// hide the whole note, or show it again
    public static func toggleWhole(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("||") && t.hasSuffix("||") && t.count >= 4 { return String(t.dropFirst(2).dropLast(2)) }
        return t.isEmpty ? s : "||\(t)||"
    }
}

/// the people who made something, for "Anyone in particular?" (peopleOf in index.html)
public func peopleOf(_ w: Work) -> [(name: String, role: String)] {
    var out: [(String, String)] = []
    let c = w.credits
    func add(_ n: String, _ role: String) { if !out.contains(where: { $0.0 == n }) { out.append((n, role)) } }
    for (key, label) in [("director", "director"), ("creator", "made by"), ("author", "author"), ("writer", "writer"), ("studio", "studio"),
                         ("dp", "cinematographer"), ("editor", "editor"), ("composer", "composer")] {
        for n in (c?[key]?.string ?? "").components(separatedBy: ", ") where !n.isEmpty { add(n, label) }
    }
    for n in (c?["cast"]?.string ?? "").components(separatedBy: ", ") where !n.isEmpty { add(n, "on screen") }
    if let cr = w.creator, !cr.isEmpty, !out.contains(where: { $0.0 == cr }) { out.insert((cr, w.kind.creatorLabel.lowercased()), at: 0) }
    return Array(out.prefix(8))
}
