import Foundation

/// "Popular this week", beyond your people (popularNow in index.html): films and shows trending
/// on TMDB, books trending on Open Library, games most looked forward to on IGDB, dealt in turn.
public enum Popular {
    /// trending/all/week: films and shows, nothing else (no people)
    public static func screen(_ d: JSONValue) -> [Work] {
        (d["results"]?.array ?? []).compactMap { r in
            let kind: Kind? = r["media_type"]?.string == "movie" ? .film : r["media_type"]?.string == "tv" ? .tv : nil
            guard let kind, let id = r["id"]?.int, let t = r["title"]?.string ?? r["name"]?.string,
                  let cover = Sources.tmdbImage(r["poster_path"]) else { return nil }
            let day = r["release_date"]?.string ?? r["first_air_date"]?.string ?? ""
            var w = Work(id: "\(kind.rawValue):\(id)", kind: kind, title: t, year: day.isEmpty ? nil : String(day.prefix(4)), cover: cover)
            // the reel leaves out what isn't out yet
            if day.count >= 10 { w.release = String(day.prefix(10)) }
            return w
        }
    }

    /// /trending/weekly.json
    public static func books(_ d: JSONValue) -> [Work] {
        (d["works"]?.array ?? d["docs"]?.array ?? []).compactMap { b in
            guard let key = b["key"]?.string, let t = b["title"]?.string, let c = b["cover_i"]?.int else { return nil }
            return Work(id: "book:" + key.replacingOccurrences(of: "/works/", with: ""), kind: .book, title: t,
                        year: b["first_publish_year"]?.int.map(String.init), cover: "https://covers.openlibrary.org/b/id/\(c)-M.jpg",
                        creator: b["author_name"]?.strings.first)
        }
    }

    /// discover/movie and discover/tv: the same shape without saying which it is
    public static func screen(_ d: JSONValue, kind: Kind) -> [Work] {
        OutSoon.screen(d, kind: kind).map(\.work).filter { $0.cover != nil }
    }

    /// one from each in turn (films, shows, books, games), so no one kind fills the row
    public static func deal(_ queues: [[Work]], max: Int = 12) -> [Work] {
        var qs = queues, out: [Work] = [], seen = Set<String>()
        while out.count < max && qs.contains(where: { !$0.isEmpty }) {
            for i in qs.indices where !qs[i].isEmpty && out.count < max {
                let w = qs[i].removeFirst()
                if seen.insert(w.id).inserted { out.append(w) }
            }
        }
        return out
    }
}

extension Feed {
    /// The Everyone feed: public posts from anyone, the most talked about first (hearts and
    /// replies, replies counting double), then the newest. Yours aren't in it.
    public static func everyone(_ es: [Entry], me: String, limit: Int = 60) -> [Entry] {
        func heat(_ e: Entry) -> Int { (e.reactions?.count ?? 0) + 2 * (e.replies?.count ?? 0) }
        var seen = Set<String>()
        return Array(es.filter { $0.userId != me && $0.roomOnly != true && $0.private != true && !quiet($0) && seen.insert($0.id).inserted }
            .sorted { (heat($0), $0.createdAt ?? $0.ratedOn) > (heat($1), $1.createdAt ?? $1.ratedOn) }
            .prefix(limit))
    }
}
