import Foundation

/// What a person may write (willNotPost) and the stricter rule for a name everybody has to
/// read (willNotName), ported from index.html. The lists come from index.html too
/// (NameFilterLists.swift, generated), so the floor is the same on both.
public enum NameFilter {
    public static let refusal = "That name doesn't go up here. Everyone in the room has to read it."

    private static func compile(_ list: [String]) -> [NSRegularExpression] {
        list.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }
    private static let nope = compile(NameFilterLists.nope)
    private static let foul = compile(NameFilterLists.foul)
    private static let foulName = compile(NameFilterLists.name)
    private static let naked = compile(NameFilterLists.naked)
    private static let nakedF = compile(NameFilterLists.nakedF)
    private static let innocent = try! NSRegularExpression(pattern: NameFilterLists.innocent)

    private static func test(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static func replace(_ re: NSRegularExpression, _ s: String, _ with: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let dressing = re(#"[\s._*\-]+"#)
    private static let notLetters = re("[^a-z]+")

    /// the usual dressing-up stripped: spaces, dots and stars between letters
    static func bare(_ t: String) -> String { replace(dressing, t.lowercased(), "") }

    /// the dressing-up undone but the gaps between words kept
    static func flat(_ t: String) -> String {
        var s = t.lowercased()
        for (from, to) in [("[@4]", "a"), ("3", "e"), ("[1!|]", "i"), ("0", "o"), ("[$5]", "s"), ("7", "t")] {
            s = replace(re(from), s, to)
        }
        return replace(notLetters, s, " ")
    }

    private static func anyOf(_ res: [NSRegularExpression], _ t: String) -> Bool {
        let f = flat(t), b = bare(t)
        return res.contains { test($0, f) || test($0, b) }
    }
    private static func stripped(_ t: String) -> String {
        replace(innocent, bare(t), "") + " " + replace(innocent, flat(t), "")
    }

    /// what a person writes
    public static func willNotPost(_ t: String) -> Bool {
        nope.contains { test($0, bare(t)) } || anyOf(foul, t) || naked.contains { test($0, stripped(t)) }
    }

    /// what everybody else has to read: the same, and the one word a review is allowed
    public static func willNotName(_ t: String) -> Bool {
        willNotPost(t) || anyOf(foulName, t) || nakedF.contains { test($0, stripped(t)) }
    }

    /// a handle: two to twenty-four, lowercase letters, digits and underscores
    public static func handleProblem(_ h: String) -> String? {
        if h.range(of: "^[a-z0-9_]{2,24}$", options: .regularExpression) == nil { return "Two to twenty-four, lowercase, no spaces." }
        if willNotName(h) { return refusal }
        return nil
    }
}
