import Foundation

/// The one-tap move on from where you are: "Watched E7" on a show, "+10 pages" on a book.
/// Used by the + menu, the app icon's quick actions and the widget (which compiles this file
/// itself, so it leans on nothing else in RoomsKit).
public struct NextStep: Equatable, Sendable {
    public var label: String
    /// what "where you're at" becomes
    public var at: String

    public init(label: String, at: String) { self.label = label; self.at = at }

    /// kind is Work.Kind's raw value ("tv", "book", ...)
    public static func after(_ at: String?, kind: String) -> NextStep? {
        let s = (at ?? "").trimmingCharacters(in: .whitespaces)
        switch kind {
        case "tv":
            if s.isEmpty { return NextStep(label: "Watched E1", at: "S1 E1") }
            guard let g = groups(#"S\s*(\d+)\s*E\s*(\d+)"#, in: s), let se = Int(g[0]), let ep = Int(g[1]) else { return nil }
            return NextStep(label: "Watched E\(ep + 1)", at: "S\(se) E\(ep + 1)")
        case "book":
            guard let g = groups(#"(\d+)\s*(?:of|/)\s*(\d+)"#, in: s), let a = Int(g[0]), let b = Int(g[1]), b > 0, a < b else { return nil }
            return NextStep(label: "+10 pages", at: "p. \(min(b, a + 10)) of \(b)")
        default:
            return nil
        }
    }

    private static func groups(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
}
