import Foundation

/// Where a link that opened the app goes: a room invite, someone's page, or a title. The
/// worker's addresses (rooms.jordandf1.workers.dev/i/CODE, /u/handle, /w/film:1) open the app
/// when it's on the phone; printrun://join/CODE and the rest work from anywhere.
public enum DeepLink: Equatable, Sendable {
    case join(String)
    case person(String)
    case work(String)
    case run(String)

    public static let host = "rooms.jordandf1.workers.dev"
    public static let scheme = "printrun"

    public static func parse(_ url: URL) -> DeepLink? {
        var parts: [String]
        if url.scheme == scheme {
            // printrun://join/CODE: the host is the first part
            parts = [url.host ?? ""] + url.pathComponents.filter { $0 != "/" }
        } else if url.scheme == "https", url.host == host {
            parts = url.pathComponents.filter { $0 != "/" }
        } else { return nil }
        guard parts.count >= 2 else { return nil }
        let what = parts[0].lowercased(), raw = parts[1].removingPercentEncoding ?? parts[1]
        switch what {
        case "i", "join":
            let code = raw.uppercased().filter { $0.isLetter || $0.isNumber }
            return (4...12).contains(code.count) ? .join(code) : nil
        case "u", "person":
            let h = raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
            return (2...24).contains(h.count) ? .person(h) : nil
        case "w", "work":
            let id = raw.filter { $0.isLetter || $0.isNumber || $0 == ":" || $0 == "-" || $0 == "_" }
            guard let k = id.split(separator: ":").first, Kind(rawValue: String(k)) != nil, id.contains(":"), id.count <= 60 else { return nil }
            return .work(id)
        case "s", "run":
            let id = raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
            return (3...60).contains(id.count) ? .run(id) : nil
        default: return nil
        }
    }

    /// the link to send for a run: a chat shows its name, who made it and a cover
    public static func link(run id: String) -> URL? { URL(string: "https://\(host)/s/\(id)/Rooms/") }

    /// the link to send for a title: a chat shows its name and cover, and it opens the app
    public static func link(work: Work, by: String? = nil) -> URL? {
        var c = URLComponents(string: "https://\(host)/w/\(work.id)/Rooms/")
        var q = [URLQueryItem(name: "t", value: work.title)]
        if let cover = work.cover, cover.hasPrefix("https://") { q.append(URLQueryItem(name: "img", value: cover)) }
        if let by { q.append(URLQueryItem(name: "by", value: by)) }
        c?.queryItems = q
        return c?.url
    }
}
