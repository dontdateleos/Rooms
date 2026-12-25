import SwiftUI
import RoomsKit

// Your AI, on the app's side: the picks it sent, found in the catalogue, then put on Up
// next, on a run, or opened as a log to check (schema v61, AI.swift).
extension AppModel {
    /// what's waiting, with the first few titles found so Home can show their covers
    func loadPicks() async {
        guard let p = try? await service.aiPicks() else { return }
        // the store's pictures don't name anyone else's app
        picks = StoreShots.drawn ? [] : p
        for pick in p.prefix(3) where pickWorks[pick.id] == nil {
            if let w = await pickWork(pick) { pickWorks[pick.id] = w }
        }
    }

    /// the title a pick means: one of yours it named, else the catalogue's best match
    func pickWork(_ p: AIPick) async -> Work? {
        if let w = pickWorks[p.id] { return w }
        if let id = p.workId, let w = snapshot?.work(id) { return w }
        let hits = await catalog.search(p.title, kinds: p.kind.map { [$0] } ?? Kind.allCases).hits
        return Importer.pick(hits, for: p.asImport)
    }

    /// Add, or Log it: a log opens filled in and only counts once you've logged it
    func takePick(_ p: AIPick) async {
        guard let w = await pickWork(p) else { Haptics.nope(); say("Couldn't find \(p.title)"); return }
        switch p.action {
        case .log:
            openLog(LogTarget(work: w, pick: p))
        case .upNext:
            if snapshot?.inUpNext(w.id) == true { say("It's already in Up next"); await decidePick(p, taken: true); return }
            if await setUpNext(w, on: true, quiet: true) { Haptics.done(); say("In Up next"); await decidePick(p, taken: true) }
        case .run:
            let name = (p.run ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let card = runsFor(w.id).first(where: { $0.owner == me?.id && $0.title.lowercased() == name.lowercased() }) {
                if card.workIds.contains(w.id) { say("It's already on \(card.title)") } else { await addToList(card, w) }
            } else {
                guard await newList(name.isEmpty ? "From \(p.sender)" : name, first: w) != nil else { return }
            }
            await decidePick(p, taken: true)
        }
    }

    /// taken, or let go: off Home either way
    func decidePick(_ p: AIPick, taken: Bool) async {
        withAnimation(.spring(duration: 0.3)) { picks.removeAll { $0.id == p.id } }
        pickWorks[p.id] = nil
        try? await service.decideAIPick(p.id, taken: taken)
        if let next = picks.first, pickWorks[next.id] == nil, let w = await pickWork(next) { pickWorks[next.id] = w }
    }
}
