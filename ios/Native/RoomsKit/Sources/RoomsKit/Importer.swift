import Foundation

/// One row of a log brought from another app: Letterboxd, Goodreads, Steam or TV Time (a
/// CSV) or Trakt (its JSON). readImport / readTrakt in index.html.
public struct ImportItem: Equatable, Sendable {
    public var title: String
    public var year: String = ""
    /// out of five, as those apps have it; nil when it wasn't rated
    public var rating: Double?
    public var date: String = ""
    public var author: String = ""
    /// Trakt says which it is; a CSV says it once for the whole file
    public var kind: Kind?
    /// Trakt hands over the TMDB id, so there's nothing to guess ("film:603")
    public var id: String?
    /// TV Time tracks episodes, not verdicts: an unrated show comes in as one you're watching
    public var now = false
    /// Trakt's watched or history: seen, never rated
    public var watched = false

    public init(title: String, year: String = "", rating: Double? = nil, date: String = "", author: String = "",
                kind: Kind? = nil, id: String? = nil, now: Bool = false, watched: Bool = false) {
        self.title = title; self.year = year; self.rating = rating; self.date = date; self.author = author
        self.kind = kind; self.id = id; self.now = now; self.watched = watched
    }

    /// half stars to Print Run's ten: 3.5★ is a 7
    public var score: Int? {
        guard let r = rating, r > 0 else { return nil }
        return max(1, min(10, Int((r * 2).rounded())))
    }

    /// the day it was logged, when the file has a real one
    public var day: String? { Importer.isDay(date) ? date : nil }
}

public struct ImportRead: Equatable, Sendable {
    /// what the whole file is of, when it says
    public var kind: Kind?
    public var items: [ImportItem]
    public init(kind: Kind?, items: [ImportItem]) { self.kind = kind; self.items = items }
}

public enum Importer {
    /// a whole export, unzipped: Letterboxd's ratings, with the days from its diary and its
    /// watchlist after; Trakt's ratings, history and watchlist as one; else the fullest file in it
    public static func read(files: [(name: String, text: String)]) -> ImportRead {
        // films you deleted, liked or listed aren't films you logged
        let files = files.filter { f in
            Set(f.name.lowercased().split(separator: "/").map(String.init)).isDisjoint(with: ["deleted", "orphaned", "likes", "lists", "__macosx"])
        }
        func base(_ n: String) -> String { n.lowercased().split(separator: "/").last.map(String.init) ?? "" }
        func csvs(_ name: String) -> [ImportItem] { files.first { base($0.name) == name }.map { csv($0.text, file: name).items } ?? [] }
        func key(_ x: ImportItem) -> String { x.id ?? x.title.lowercased() + "|" + x.year }

        if files.contains(where: { base($0.name) == "ratings.csv" }) {
            var rated = csvs("ratings.csv").filter { $0.rating != nil }
            let diary = Dictionary(csvs("diary.csv").map { (key($0), $0) }, uniquingKeysWith: { a, b in a.date >= b.date ? a : b })
            for i in rated.indices { if let d = diary[key(rated[i])], d.day != nil { rated[i].date = d.date } }
            var had = Set(rated.map(key))
            rated += diary.values.filter { $0.rating != nil && had.insert(key($0)).inserted }.sorted { $0.date < $1.date }
            had.formUnion(diary.keys); had.formUnion(csvs("watched.csv").map(key))
            return ImportRead(kind: .film, items: rated + csvs("watchlist.csv").filter { !had.contains(key($0)) })
        }
        let json = files.filter { f in
            let n = base(f.name)
            return n.hasSuffix(".json") && ["rating", "watched", "history", "watchlist"].contains { n.contains($0) }
        }
        if !json.isEmpty {
            var order: [String] = [], by: [String: ImportItem] = [:]
            for x in json.flatMap({ trakt($0.text).items }) {
                let k = key(x)
                guard var was = by[k] else { order.append(k); by[k] = x; continue }
                was.rating = was.rating ?? x.rating
                was.watched = was.watched || x.watched
                was.date = max(was.date, x.date)
                by[k] = was
            }
            let items = order.compactMap { by[$0] }
            return ImportRead(kind: items.allSatisfy { $0.kind == items.first?.kind } ? items.first?.kind : nil, items: items)
        }
        return files.map { read($0.text, file: base($0.name)) }.max { $0.items.count < $1.items.count } ?? ImportRead(kind: nil, items: [])
    }

    /// a file's JSON is Trakt's; anything else is read as a CSV
    /// `file`: its name, since Letterboxd's watched.csv and watchlist.csv look the same inside
    public static func read(_ text: String, file: String = "") -> ImportRead {
        let t = text.drop { $0.isWhitespace }
        return t.first == "[" || t.first == "{" ? trakt(text) : csv(text, file: file)
    }

    /// quoted cells, doubled quotes, \r\n or \n; rows with nothing in them go
    public static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = String.UnicodeScalarView()
        var quoted = false
        let s = Array(text.unicodeScalars)
        var i = 0
        while i < s.count {
            let c = s[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < s.count && s[i + 1] == "\"" { cell.append(c); i += 1 } else { quoted = false }
                } else { cell.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == "," { row.append(String(cell)); cell = .init() }
            else if c == "\n" { row.append(String(cell)); rows.append(row); row = []; cell = .init() }
            else if c != "\r" { cell.append(c) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { row.append(String(cell)); rows.append(row) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    /// letterboxd: Date,Name,Year,Letterboxd URI,Rating · goodreads: Title,Author,My Rating,Date Read
    /// · steam: name,hours · TV Time: tv_show_name,episode… — anything with a title column works
    public static func csv(_ text: String, file: String = "") -> ImportRead {
        let rows = parseCSV(text)
        guard rows.count >= 2 else { return ImportRead(kind: nil, items: []) }
        let head = rows[0].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        func col(_ names: String...) -> Int? { names.lazy.compactMap { head.firstIndex(of: $0) }.first }
        guard let iTitle = col("name", "title", "game", "book title", "movie_name", "movie name", "series_name", "series name",
                               "tv_show_name", "show_name", "show name", "show", "series", "movie") else {
            return ImportRead(kind: nil, items: [])
        }
        let iYear = col("year", "original publication year", "first published")
        let iRating = col("rating", "my rating", "score")
        let iDate = col("watched date", "date read", "date", "date added", "watched_at", "created_at", "updated_at")
        let iAuthor = col("author", "director", "developer")
        let tvTime = col("series_name", "tv_show_name", "show_name", "series name", "show name") != nil
        let kind: Kind? = tvTime ? .tv
            : col("movie_name", "movie name") != nil ? .film
            : col("letterboxd uri") != nil ? .film
            : col("my rating") != nil || col("author") != nil ? .book
            : col("hours") != nil || col("app id", "appid") != nil ? .game
            : nil
        // Goodreads says which shelf each book is on; a diary, or Letterboxd's watched.csv, is
        // all things you've seen. Seen but never rated has nothing to log and isn't up next
        let iShelf = col("exclusive shelf")
        let seen = col("watched date") != nil || file.lowercased().hasPrefix("watched")
        func at(_ r: [String], _ i: Int?) -> String {
            guard let i, i < r.count else { return "" }
            return r[i].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let items: [ImportItem] = rows.dropFirst().compactMap { r in
            let title = iShelf != nil ? plainTitle(at(r, iTitle)) : at(r, iTitle)
            guard !title.isEmpty else { return nil }
            let rating = Double(at(r, iRating)).flatMap { $0 > 0 ? $0 : nil }
            let shelf = at(r, iShelf).lowercased()
            return ImportItem(title: title, year: String(at(r, iYear).prefix(4)), rating: rating,
                              date: Importer.dayOf(at(r, iDate)), author: at(r, iAuthor),
                              now: tvTime || shelf == "currently-reading",
                              watched: seen || !["", "to-read", "currently-reading"].contains(shelf))
        }
        // an episode log is a row per episode: one show, many rows — keep each title once,
        // the rated row over the unrated one, then the later
        var order: [String] = [], once: [String: ImportItem] = [:]
        for x in items {
            let k = x.title.lowercased() + "|" + x.year
            guard let was = once[k] else { order.append(k); once[k] = x; continue }
            if (was.rating == nil && x.rating != nil) || ((was.rating == nil) == (x.rating == nil) && x.date > was.date) { once[k] = x }
        }
        return ImportRead(kind: kind, items: order.compactMap { once[$0] })
    }

    /// Trakt's export: ratings, watched, history or watchlist files, each entry carrying the
    /// film or show with its TMDB id. Ratings are out of ten.
    public static func trakt(_ text: String) -> ImportRead {
        guard let data = text.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) else {
            return ImportRead(kind: nil, items: [])
        }
        var rows: [[String: Any]] = []
        if let a = j as? [Any] { rows = a.compactMap { $0 as? [String: Any] } }
        else if let o = j as? [String: Any] {
            for v in o.values {
                if let a = v as? [Any] { rows += a.compactMap { $0 as? [String: Any] } }
                else if let d = v as? [String: Any] { rows.append(d) }
            }
        }
        var order: [String] = [], by: [String: ImportItem] = [:]
        for r in rows {
            let movie = r["movie"] as? [String: Any]
            guard let m = movie ?? (r["show"] as? [String: Any]), let title = m["title"] as? String, !title.isEmpty else { continue }
            let kind: Kind = movie != nil ? .film : .tv
            let year = (m["year"]).map { "\($0)" } ?? ""
            let tmdb = ((m["ids"] as? [String: Any])?["tmdb"]).flatMap { v -> String? in
                if let n = v as? NSNumber { return n.stringValue }
                if let s = v as? String, !s.isEmpty { return s }
                return nil
            }
            let key = kind.rawValue + ":" + (tmdb ?? title.lowercased() + year)
            if by[key] == nil { order.append(key) }
            var x = by[key] ?? ImportItem(title: title, year: year, kind: kind, id: tmdb.map { "\(kind.rawValue):\($0)" })
            if let n = r["rating"] as? NSNumber, r["episode"] == nil, r["season"] == nil, x.rating == nil {
                x.rating = n.doubleValue / 2
            }
            let when = ["rated_at", "last_watched_at", "watched_at", "listed_at"].lazy
                .compactMap { r[$0] as? String }.first.map { String($0.prefix(10)) } ?? ""
            if when > x.date { x.date = when }
            if r["plays"] != nil || r["watched_at"] != nil || r["last_watched_at"] != nil { x.watched = true }
            by[key] = x
        }
        let items = order.compactMap { by[$0] }
        let first = items.first?.kind
        return ImportRead(kind: items.allSatisfy { $0.kind == first } ? first : nil, items: items)
    }

    /// Goodreads puts the series on the end, "Leviathan Wakes (The Expanse, #1)", which no
    /// catalogue has in its titles
    static func plainTitle(_ t: String) -> String {
        let s = t.replacingOccurrences(of: #"\s*\([^()]*#[^()]*\)\s*$"#, with: "", options: .regularExpression)
        return s.isEmpty ? t : s
    }

    /// a title as its words, without case, accents or punctuation
    static func words(_ t: String) -> [String] {
        t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .replacingOccurrences(of: "&", with: " and ")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// what a row is, of what the catalog found, or nil when nothing's close enough: a row we
    /// couldn't match is listed for you, a wrong film in your log isn't. The title has to be the
    /// same, or one the start of the other ("Say Nothing: A True Story"). A film or show has to be
    /// within a year; a book's year is only its edition's, so its author breaks a tie instead
    public static func match(_ hits: [Work], for x: ImportItem, kind: Kind) -> Work? {
        let want = words(x.title)
        let screen = kind == .film || kind == .tv
        let close = hits.filter { h in
            let have = words(h.title)
            return !have.isEmpty && !want.isEmpty && (have.starts(with: want) || want.starts(with: have))
        }
        // called something else here, but it's what the search put first and it's from that year
        guard !close.isEmpty else { return screen && !x.year.isEmpty ? hits.first.flatMap { $0.year == x.year ? $0 : nil } : nil }
        let same = close.filter { words($0.title) == want }
        let best = same + close.filter { words($0.title) != want }
        if screen, let y = Int(x.year) {
            return best.first { $0.year == x.year } ?? best.first { h in h.year.flatMap { Int($0) }.map { abs($0 - y) <= 1 } ?? false }
        }
        if let last = words(x.author).last, let by = best.first(where: { words($0.creator ?? "").contains(last) }) { return by }
        return best.first { !x.year.isEmpty && $0.year == x.year } ?? best.first
    }

    /// of what the catalog found, the one from the right year, else the first
    public static func pick(_ hits: [Work], for x: ImportItem) -> Work? {
        hits.first { x.year.isEmpty || $0.year == x.year } ?? hits.first
    }

    /// the day as yyyy-MM-dd, from what the files write: 2024-01-06 (Letterboxd, with or
    /// without a time after it), 2024/01/06 (Goodreads), 1/6/2024 (month first, as US exports
    /// do), or "" when it isn't a day at all
    public static func dayOf(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespaces)
        let head = String(t.prefix(10))
        if isDay(head) { return head }
        let parts = t.split(whereSeparator: { $0 == "/" || $0 == "-" || $0 == "." || $0 == " " || $0 == "T" }).prefix(3).map(String.init)
        guard parts.count == 3, let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2]) else { return "" }
        let (y, m, d): (Int, Int, Int)
        if parts[0].count == 4 { (y, m, d) = (a, b, c) }
        else if parts[2].count == 4 { (y, m, d) = b > 12 ? (c, a, b) : (a > 12 ? (c, b, a) : (c, a, b)) }
        else { return "" }
        guard (1900...2100).contains(y), (1...12).contains(m), (1...31).contains(d) else { return "" }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func isDay(_ s: String) -> Bool {
        s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    /// what a row comes in as, or why it doesn't
    public enum Plan: Equatable, Sendable { case log(Int), watching, upNext, leftOut }

    /// `shelve`: anything without a rating goes on Up next (else it's left out)
    public static func plan(_ x: ImportItem, shelve: Bool) -> Plan {
        if let s = x.score { return .log(s) }
        if !shelve || (x.watched && !x.now) { return .leftOut }
        return x.now ? .watching : .upNext
    }
}
