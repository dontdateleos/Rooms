import Foundation

/// Your titles as the iPhone's own search and Siri know them: a name, a line under it, and the
/// id to open. Kept on the phone.
public struct Findable: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var line: String
    public init(id: String, title: String, line: String) { self.id = id; self.title = title; self.line = line }

    /// the title as one piece of text, so Siri can hand it back and it needs no looking up
    public var token: String { [id, title, line].map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n") }
    public init?(token: String) {
        let p = token.components(separatedBy: "\n")
        guard p.count == 3, !p[0].isEmpty, !p[1].isEmpty else { return nil }
        self.init(id: p[0], title: p[1], line: p[2])
    }

    public init(_ w: Work, note: String? = nil) {
        self.init(id: w.id, title: w.title, line: [w.kind.label, w.year, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
    }

    /// what you're on, then Up next, then your log, each title once. A "Just me" log is found by
    /// its name but never says its stars, as search shows on a locked phone
    public static func all(_ s: Snapshot, most: Int = 2000) -> [Findable] {
        var had = Set<String>(), out: [Findable] = []
        func add(_ w: Work?, _ note: String?) {
            guard out.count < most, let w, !PartID.isPart(w.id), !w.title.isEmpty, had.insert(w.id).inserted else { return }
            out.append(Findable(w, note: note))
        }
        for n in s.nows where n.userId == s.me.id { add(n.work ?? s.work(n.workId), "on the go") }
        for i in s.upNext { add(i.work ?? s.work(i.workId), "on your Up next") }
        for e in s.mine { add(e.work ?? s.work(e.workId), e.private == true ? "in your log" : "you gave it " + Score.label(e.score)) }
        return out
    }

    /// the ones you'd say out loud next: what you're on and what's on Up next
    public static func next(_ s: Snapshot, most: Int = 60) -> [Findable] {
        var had = Set<String>()
        let works = s.nows.filter { $0.userId == s.me.id }.map { $0.work ?? s.work($0.workId) } + s.upNext.map { $0.work ?? s.work($0.workId) }
        return works.compactMap { $0 }.filter { !PartID.isPart($0.id) && !$0.title.isEmpty && had.insert($0.id).inserted }
            .prefix(most).map { Findable($0) }
    }
}
