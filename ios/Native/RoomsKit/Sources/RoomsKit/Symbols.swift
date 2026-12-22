import Foundation

/// Print Run's cut-out symbols (tools/symbols, drawn in the app's assets as "sym-<name>").
/// Which one stands for a log reason, a room, a kind. Pure, so it's tested here.
public enum Symbols {
    /// the reasons on the log sheet, each with its picture. Anything not here (a person, an
    /// old reason) simply goes without
    static let reasons: [String: String] = [
        // loved
        "the acting": "mask", "the story": "book", "how it looked": "eye", "the music": "note",
        "great lines": "quote", "kept me hooked": "hook", "surprised me": "bolt",
        "all-time favourite": "crown", "perfect": "star", "stuck with me": "pin",
        "rewatching this": "loop", "rereading this": "loop", "replaying this": "loop",
        "the characters": "person", "better each season": "up", "binged it": "couch",
        "never a bad episode": "star", "the writing": "nib", "the world": "globe",
        "the ideas": "bulb", "couldn't put it down": "hook", "how it plays": "pad",
        "the levels": "stairs", "couldn't stop playing": "hook",
        "the ending": "flame",
        // middling
        "fun enough": "popcorn", "slow start": "snail", "too long": "hourglass",
        "great idea, messy": "bulb", "worth one watch": "ticket", "worth one read": "ticket",
        "worth one play": "ticket", "worth finishing": "flag", "filler episodes": "hourglass",
        "uneven": "zigzag", "better early on": "down", "the middle dragged": "snail",
        "too grindy": "gear", "rough edges": "zigzag",
        // let down
        "dragged": "snail", "slow": "snail", "predictable": "arrow", "flat characters": "person",
        "overhyped": "balloon", "not for me": "cross", "jumped the shark": "shark",
        "lost me": "door", "repetitive": "loop", "buggy": "bug", "clunky controls": "pad",
        // hated
        "boring": "moon", "made no sense": "qmark", "walked out": "door", "annoying": "bug",
        "waste of time": "hourglass", "waste of money": "coin", "hated it": "skull",
        "gave up on it": "door", "didn't finish": "door", "badly written": "cross",
        "broken": "cross", "dropped it": "door", "frustrating": "cloud",
    ]

    public static func reason(_ r: String) -> String? { reasons[r] }

    /// the mark for each kind, on Up next and covers
    public static func kind(_ k: Kind) -> String {
        switch k { case .film: "reel"; case .tv: "tv"; case .book: "tome"; case .game: "pad" }
    }

    /// what a room can wear, in the order the picker shows them. Same list as the
    /// rooms_symbol_ok check in schema.sql
    public static let rooms = ["disco", "cloche", "popcorn", "couch", "moon", "ticket", "cocktail", "cup",
                               "ghost", "cat", "shark", "flame", "note", "reel", "tome", "pad",
                               "globe", "mountain", "heart", "star", "crown", "skull", "bolt", "bulb"]

    /// a room with none picked still gets one, the same every time
    public static func room(_ r: Room) -> String {
        if let s = r.symbol, rooms.contains(s) { return s }
        let n = r.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return rooms[n % rooms.count]
    }

    /// your year, as symbols: the reasons you picked most, each with how often, biggest first
    public static func year(_ entries: [Entry], limit: Int = 10) -> [(symbol: String, n: Int)] {
        var n: [String: Int] = [:]
        for e in entries { for s in Set((e.loved ?? []).compactMap(reason)) { n[s, default: 0] += 1 } }
        return n.map { (symbol: $0.key, n: $0.value) }
            .sorted { $0.n != $1.n ? $0.n > $1.n : $0.symbol < $1.symbol }
            .prefix(limit).map { $0 }
    }
}
