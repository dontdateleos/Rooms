import SwiftUI
import RoomsKit

/// Your services, where Up next streams on them, and what's turned up there since the app
/// last looked (myServices, svcStore, svcFill and arrivedList in index.html). All of it is
/// kept on the phone, as the web app keeps it in localStorage.
@MainActor @Observable final class ServiceWatch {
    struct Look: Codable { var at: Double; var on: [String] }
    struct Arrival: Codable, Hashable, Identifiable {
        var id: String
        var svc: String
        var at: Double
        var seen = false
        var key: String { id + "|" + svc }
    }

    private(set) var mine: [String]
    private(set) var looks: [String: Look]
    private(set) var arrivals: [Arrival]
    @ObservationIgnored private var said: Set<String>
    @ObservationIgnored private var busy = false
    /// the demo's own before, so Thief can have just arrived on Netflix
    @ObservationIgnored private var demoBefore: [String: [String]] = [:]
    private let demo: Bool

    private static let d = UserDefaults.standard

    init(demo: DemoData?) {
        self.demo = demo != nil
        if let demo {
            mine = demo.services; looks = [:]; arrivals = []; said = []; demoBefore = demo.providersBefore.mapValues { Services.keys($0) }
        } else {
            mine = Self.d.stringArray(forKey: "services") ?? []
            looks = Self.d.data(forKey: "svcLooks").flatMap { try? JSONDecoder().decode([String: Look].self, from: $0) } ?? [:]
            arrivals = Self.d.data(forKey: "arrived").flatMap { try? JSONDecoder().decode([Arrival].self, from: $0) } ?? []
            said = Set(Self.d.stringArray(forKey: "arrivedSaid") ?? [])
        }
    }

    func toggle(_ key: String) {
        if mine.contains(key) { mine.removeAll { $0 == key } } else { mine.append(key) }
        if !demo { Self.d.set(mine, forKey: "services") }
    }

    /// which of your services a title is on, as the last look found it
    func onMine(_ id: String) -> [String] { (looks[id]?.on ?? []).filter { mine.contains($0) } }

    /// what's arrived in the last ten days, not yet waved off, for things still on Up next
    func news(upNext: Set<String>, logged: (String) -> Bool) -> [Arrival] {
        let cut = Date().timeIntervalSince1970 - 10 * 86400
        return arrivals.filter { !$0.seen && $0.at > cut && upNext.contains($0.id) && !logged($0.id) }
    }

    /// one of them waved off
    func gotIt(_ one: Arrival) {
        arrivals = arrivals.map { var a = $0; if a.key == one.key { a.seen = true }; return a }
        save()
    }

    func gotIt() {
        arrivals = arrivals.map { var a = $0; a.seen = true; return a }
        save()
    }

    /// look again at where Up next's films and shows stream, a day apart at most, 24 a time;
    /// returns what's newly on one of yours, said once each
    func look(_ works: [Work], catalog: Catalog, region: String, today: String) async -> [(Work, String)] {
        guard !busy, !mine.isEmpty else { return [] }
        busy = true
        defer { busy = false }
        let now = Date().timeIntervalSince1970
        let todo = works.filter { ($0.kind == .film || $0.kind == .tv) && !$0.isPart && !(($0.release ?? "") > today)
            && !(looks[$0.id].map { now - $0.at < 86400 } ?? false) }.prefix(24)
        var fresh: [(Work, String)] = []
        for w in todo {
            guard let got = await catalog.watch(w, region: region) else { continue }
            let on = Services.keys(got.included.map(\.name))
            let before = looks[w.id]?.on ?? demoBefore[w.id]
            for k in Services.arrived(before: before, now: on, mine: mine) where !arrivals.contains(where: { $0.id == w.id && $0.svc == k }) {
                arrivals.append(Arrival(id: w.id, svc: k, at: now))
                if said.insert(w.id + "|" + k).inserted { fresh.append((w, k)) }
            }
            looks[w.id] = Look(at: now, on: on)
        }
        if !todo.isEmpty { save() }
        return fresh
    }

    private func save() {
        guard !demo else { return }
        let cut = Date().timeIntervalSince1970 - 10 * 86400
        arrivals = Array(arrivals.filter { $0.at > cut }.suffix(20))
        if let a = try? JSONEncoder().encode(looks) { Self.d.set(a, forKey: "svcLooks") }
        if let a = try? JSONEncoder().encode(arrivals) { Self.d.set(a, forKey: "arrived") }
        Self.d.set(Array(said.suffix(60)), forKey: "arrivedSaid")
    }
}
