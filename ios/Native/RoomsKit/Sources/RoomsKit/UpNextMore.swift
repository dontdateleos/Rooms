import Foundation

/// Under Up next: the episodes coming this week for shows you care about (nextEpisodes and
/// paintTvWeek in index.html), and the next one in a series you've started (paintSeriesNext).
public enum TVWeek {
    public struct Row: Hashable, Sendable, Identifiable {
        public var work: Work
        public var episode: Airing.Episode
        /// days from today: -1 yesterday, 0 today, 3 in three days
        public var gap: Int
        public var id: String { "\(work.id)|\(episode.season)|\(episode.number)" }
    }

    /// shows you're on, shows on Up next that are out, and shows you rated in the last 90 days,
    /// unless the last thing you said about one is that you'd stopped
    public static func shows(_ s: Snapshot, today: String) -> [Work] {
        var ids: [String] = []
        func add(_ id: String) { if !ids.contains(id) { ids.append(id) } }
        for n in s.nows where n.userId == s.me.id && !PartID.isPart(n.workId) && n.workId.hasPrefix("tv:") { add(n.workId) }
        for i in s.upNext where i.workId.hasPrefix("tv:") && !PartID.isPart(i.workId) {
            if let w = i.work ?? s.work(i.workId), !((w.release ?? "") > today) { add(i.workId) }
        }
        let since = Stamp.date(today).map { Stamp.dayString($0.addingTimeInterval(-90 * 86400)) } ?? ""
        var last: [String: Entry] = [:]
        for e in s.mine + s.myParts where e.workId.hasPrefix("tv:") {
            let show = PartID.showOf(e.workId)
            if let had = last[show], (had.ratedOn, had.createdAt ?? "") >= (e.ratedOn, e.createdAt ?? "") { continue }
            last[show] = e
        }
        for (show, e) in last.sorted(by: { ($0.value.ratedOn, $0.key) > ($1.value.ratedOn, $1.key) }) where e.ratedOn >= since && !e.gaveUp { add(show) }
        return ids.prefix(16).compactMap { s.work($0) }
    }

    /// the episode out in the last two days or coming in the next week, soonest first, six at most
    public static func near(_ shows: [(Work, Airing)], today: String) -> [Row] {
        guard let t = Stamp.date(today) else { return [] }
        var out: [Row] = []
        for (w, a) in shows {
            let near = [a.last, a.next].compactMap { $0 }.compactMap { ep -> Row? in
                guard let d = Stamp.date(ep.air) else { return nil }
                let gap = Int((d.timeIntervalSince(t) / 86400).rounded())
                return gap >= -2 && gap <= 7 ? Row(work: w, episode: ep, gap: gap) : nil
            }
            if let first = near.first { out.append(first) }
        }
        var seen = Set<String>()
        return out.sorted { $0.gap < $1.gap }.filter { seen.insert($0.id).inserted }.prefix(6).map { $0 }
    }

    /// "S5 E3 · Hello Goodbye", the name left off when it's only "Episode 3"
    public static func label(_ ep: Airing.Episode) -> String {
        let plain = ep.name.isEmpty || ep.name.lowercased().hasPrefix("episode ") && Int(ep.name.dropFirst(8)) != nil
        return "S\(ep.season) E\(ep.number)" + (plain ? "" : " · " + ep.name)
    }

    /// "Out today", "Out yesterday", "Out Monday", "Tomorrow", "Friday" (epDay)
    public static func when(_ gap: Int, today: Date = Date(), calendar: Calendar = .current) -> String {
        let day = calendar.date(byAdding: .day, value: gap, to: today) ?? today
        let name = day.formatted(.dateTime.weekday(.wide))
        switch gap {
        case 0: return "Out today"
        case -1: return "Out yesterday"
        case ..<0: return "Out " + name
        case 1: return "Tomorrow"
        default: return name
        }
    }
}

public enum SeriesNext {
    public struct Row: Hashable, Sendable, Identifiable {
        /// the one you finished, whose series it is
        public var from: Work
        public var series: String
        public var part: Series.Part
        /// its place, "2 of 6"
        public var n: Int
        public var of: Int
        public var id: String { series + "|" + part.title }
    }

    /// what you've finished lately, newest first: no shows, no seasons or episodes
    public static func recent(_ s: Snapshot, limit: Int = 40) -> [Work] {
        var seen = Set<String>(), out: [Work] = []
        for e in s.mine.sorted(by: { ($0.ratedOn, $0.createdAt ?? "") > ($1.ratedOn, $1.createdAt ?? "") }) {
            guard !PartID.isPart(e.workId), seen.insert(e.workId).inserted, let w = e.work ?? s.work(e.workId), w.kind != .tv else { continue }
            out.append(w)
            if out.count >= limit { break }
        }
        return out
    }

    /// for each series you're into, the first part after the last one you logged that you
    /// haven't logged or put on Up next; three at most, one per series
    public static func rows(_ s: Snapshot, known: [String: Series], limit: Int = 3) -> [Row] {
        let queued = Set(s.upNext.map(\.workId))
        var named = Set<String>(), out: [Row] = []
        for w in recent(s) {
            guard let sr = known[w.id], !named.contains(sr.name) else { continue }
            guard let last = sr.parts.lastIndex(where: { p in p.id.map { s.logged($0) } ?? false }) else { continue }
            // you put the last one down: the next isn't something to suggest
            if let id = sr.parts[last].id, s.myEntry(id)?.gaveUp == true { named.insert(sr.name); continue }
            let rest = sr.parts.enumerated().dropFirst(last + 1)
            guard let (i, next) = rest.first(where: { _, p in !(p.id.map { s.logged($0) || queued.contains($0) } ?? false) }) else { continue }
            named.insert(sr.name)
            out.append(Row(from: w, series: sr.name, part: next, n: i + 1, of: sr.parts.count))
            if out.count >= limit { break }
        }
        return out
    }
}
