import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Cloudflare worker (worker.js): TMDB, IGDB, Open Library and Wikidata series through
/// one host, so the app holds no keys.
public struct WorkerClient: @unchecked Sendable {
    public static let defaultBase = URL(string: "https://rooms.jordandf1.workers.dev")!
    /// The worker serves only the app's own origins and turns everything else away (403 "not
    /// this origin"). The iPhone app has always been allowed in as Capacitor's address, so the
    /// native app says the same: without it every search and lookup fails.
    public static let origin = "capacitor://localhost"
    public var base: URL
    public var session: URLSession

    public init(base: URL = WorkerClient.defaultBase, session: URLSession = .shared) {
        self.base = base; self.session = session
    }

    public enum Failure: LocalizedError {
        case status(String, Int)
        public var errorDescription: String? { if case .status(let what, let code) = self { return "\(what) \(code)" }; return nil }
    }

    /// GET /3/{path}?... (TMDB)
    public func tmdbURL(_ path: String, _ params: [String: String] = [:]) -> URL { url("/3/" + path.trimmingPrefix("/"), params) }
    /// GET /ol/{path}?... (Open Library)
    public func openLibraryURL(_ path: String, _ params: [String: String] = [:]) -> URL { url("/ol/" + path.trimmingPrefix("/"), params) }
    /// GET /wd/series?ol=... (a book's series, from Wikidata)
    public func seriesURL(openLibrary key: String) -> URL { url("/wd/series", ["ol": key]) }

    public func tmdb(_ path: String, _ params: [String: String] = [:]) async throws -> JSONValue {
        try await get(tmdbURL(path, params), "TMDB")
    }
    public func openLibrary(_ path: String, _ params: [String: String] = [:]) async throws -> JSONValue {
        try await get(openLibraryURL(path, params), "Open Library")
    }
    public func series(openLibrary key: String) async throws -> JSONValue {
        try await get(seriesURL(openLibrary: key), "Series")
    }
    /// POST /igdb/{endpoint} with an IGDB query as plain text
    public func igdb(_ endpoint: String, body: String) async throws -> JSONValue {
        var r = request(url("/igdb/" + endpoint, [:]))
        r.httpMethod = "POST"
        r.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(body.utf8)
        return try await send(r, "IGDB")
    }

    func url(_ path: String, _ params: [String: String]) -> URL {
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.path = (c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path) + path
        if !params.isEmpty { c.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return c.url!
    }

    /// every request to the worker names the app's origin
    func request(_ u: URL) -> URLRequest {
        var r = URLRequest(url: u)
        r.setValue(Self.origin, forHTTPHeaderField: "Origin")
        return r
    }

    private func get(_ u: URL, _ what: String) async throws -> JSONValue { try await send(request(u), what) }

    private func send(_ r: URLRequest, _ what: String) async throws -> JSONValue {
        let (data, resp) = try await session.data(for: r)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw Failure.status(what, h.statusCode) }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}

extension String {
    func trimmingPrefix(_ p: String) -> String { hasPrefix(p) ? String(dropFirst(p.count)) : self }
}
