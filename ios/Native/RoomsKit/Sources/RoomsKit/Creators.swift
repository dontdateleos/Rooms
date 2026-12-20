import Foundation

/// A creator's page (creatorWorks in index.html): everything a director, showrunner, author
/// or studio made, newest first, and how far through it you are.
public enum Creators {
    /// person/{id}/combined_credits: the films they directed and the shows they created;
    /// failing that, what they wrote
    public static func screen(_ cr: JSONValue, name: String) -> [Work] {
        let crew = cr["crew"]?.array ?? []
        func pick(_ test: (JSONValue) -> Bool) -> [Work] {
            var seen = Set<String>()
            return crew.filter(test).compactMap { r in
                let kind: Kind = r["media_type"]?.string == "tv" ? .tv : .film
                guard let id = r["id"]?.int, let t = r["title"]?.string ?? r["name"]?.string else { return nil }
                let wid = "\(kind.rawValue):\(id)"
                guard seen.insert(wid).inserted else { return nil }
                let date = r["release_date"]?.string ?? r["first_air_date"]?.string ?? ""
                var w = Work(id: wid, kind: kind, title: t, year: date.isEmpty ? nil : String(date.prefix(4)),
                             cover: Sources.tmdbImage(r["poster_path"]), creator: name)
                if !date.isEmpty { w.release = date }
                return w
            }
        }
        var made = pick { r in
            let job = r["job"]?.string, type = r["media_type"]?.string
            return (job == "Director" && type == "movie") || (job == "Creator" && type == "tv")
        }
        if made.isEmpty { made = pick { ["Screenplay", "Writer", "Novel"].contains($0["job"]?.string ?? "") } }
        return newestFirst(made)
    }

    /// search.json?author=: their books, one per title, the most printed first, then by year
    public static func books(_ d: JSONValue, name: String) -> [Work] {
        var titles = Set<String>()
        let want = name.lowercased()
        let rows: [Work] = (d["docs"]?.array ?? []).compactMap { b in
            guard (b["author_name"]?.strings ?? []).contains(where: { $0.lowercased() == want }),
                  let key = b["key"]?.string, let t = b["title"]?.string, titles.insert(t.lowercased()).inserted else { return nil }
            var w = Work(id: "book:" + key.replacingOccurrences(of: "/works/", with: ""), kind: .book, title: t,
                         year: b["first_publish_year"].flatMap { $0.int.map(String.init) ?? $0.string }, creator: name)
            if let c = b["cover_i"]?.int { w.cover = "https://covers.openlibrary.org/b/id/\(c)-M.jpg" }
            w.length = b["number_of_pages_median"]?.int
            return w
        }
        return newestFirst(Array(rows.prefix(40)))
    }

    /// games with the studio among their makers
    public static func games(_ g: JSONValue, name: String) -> [Work] {
        newestFirst((g.array ?? []).compactMap { x in
            guard var w = Sources.game(x) else { return nil }
            w.creator = name
            if let s = x["first_release_date"]?.int {
                w.release = String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(s))).prefix(10))
            }
            return w
        })
    }

    /// newest first; undated at the end
    static func newestFirst(_ ws: [Work]) -> [Work] {
        ws.enumerated().sorted { a, b in
            let x = a.element.release ?? a.element.year ?? "", y = b.element.release ?? b.element.year ?? ""
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
    }

    /// films and shows sit together on a director's page; books and games keep to themselves
    public static func sameShelf(_ a: Kind, _ b: Kind) -> Bool {
        a == b || ([.film, .tv].contains(a) && [.film, .tv].contains(b))
    }

    /// the works already out (the unreleased stay, but don't count), and how many you've had
    public static func tally(_ ws: [Work], snap: Snapshot, today: String) -> (seen: Int, out: Int) {
        let out = ws.filter { ($0.release ?? $0.year ?? "0") <= today }
        return (out.filter { snap.logged($0.id) }.count, out.count)
    }
}
