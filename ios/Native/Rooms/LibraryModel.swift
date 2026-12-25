import SwiftUI
import RoomsKit

/// "Which do you like more?": two covers, tap one (vsHTML/askRank in index.html)
struct RankAsk: Identifiable {
    let id = UUID()
    var first: Work
    var second: Work
    var sub: String
    var skip: String
    var answer: (RankAnswer) -> Void
}

extension AppModel {
    // MARK: Ranked

    /// asks, and waits for the tap; the sheet going away is .stop. One sheet stays up for a
    /// whole run of questions, the next pair sliding in, and goes when the run ends (endRank):
    /// closing it between questions had the old sheet's goodbye answer .stop for the new one
    func askRank(_ a: Work, _ b: Work, sub: String, skip: String) async -> RankAnswer {
        await withCheckedContinuation { (c: CheckedContinuation<RankAnswer, Never>) in
            var done = false
            let ask = RankAsk(first: a, second: b, sub: sub, skip: skip) { r in
                guard !done else { return }
                done = true
                c.resume(returning: r)
            }
            if ranking == nil { ranking = ask }
            else { withAnimation(.spring(duration: 0.35)) { ranking = ask } }
        }
    }

    /// the sheet was swiped away: the question waiting is answered .stop
    func dropRank() {
        let a = ranking
        ranking = nil
        a?.answer(.stop)
    }

    private func endRank() { ranking = nil }

    /// a kind with things in it and no order yet gets one, from your scores (ensureMyRank)
    func seedRanks() async {
        // a failed read of your orders looks like having none: never seed over those
        guard let me, let s = snapshot, s.ranksLoaded else { return }
        var did = false
        for k in Kind.allCases where Library.savedOrder(s, kind: k)?.items.isEmpty ?? true {
            let seed = Rank.seed(s, kind: k)
            guard !seed.isEmpty else { continue }
            _ = try? await service.saveRank(k, items: seed, userId: me.id, listId: Library.savedOrder(s, kind: k)?.listId)
            did = true
        }
        if did { await load() }
    }

    func saveRankOrder(_ k: Kind, _ items: [String]) async {
        guard let me, var s = snapshot else { return }
        // your order didn't load: what's on screen isn't it, so never save over the real one
        guard s.ranksLoaded else { Haptics.nope(); say("Couldn't load your order. Try again in a moment."); await load(); return }
        let listId = Library.savedOrder(s, kind: k)?.listId
        // show it now
        if let id = listId {
            s.topItems.removeAll { $0.topListId == id }
            s.topItems += items.enumerated().map { TopListItem(topListId: id, workId: $1, rank: $0 + 1) }
            snapshot = s
        }
        do { try await service.saveRank(k, items: items, userId: me.id, listId: listId) }
        catch { Haptics.nope(); say("Couldn't save your order") }
        await load()
    }

    /// dragged to a new place
    func moveRank(_ k: Kind, from: Int, to: Int) async {
        guard let s = snapshot else { return }
        var items = Library.ranked(s, kind: k).placed
        guard items.indices.contains(from), from != to else { return }
        let id = items.remove(at: from)
        items.insert(id, at: min(max(0, to), items.count))
        Haptics.tap()
        await saveRankOrder(k, items)
    }

    /// "Place it", or held still to place it again from scratch (rankInsert)
    func placeRank(_ workId: String, again: Bool = false) async {
        guard let s = snapshot, let w = work(workId) else { return }
        let k = w.kind
        let order = Library.ranked(s, kind: k).placed
        let out = await Rank.insert(workId, into: order, in: s, again: again) { [weak self] a, b in
            guard let self, let wa = self.work(a), let wb = self.work(b) else { return .skip }
            return await self.askRank(wa, wb, sub: "Placing \(wa.title) among your \(k.plural.lowercased()).",
                                      skip: again ? "Leave it where it was" : "Skip · place it by my rating")
        }
        endRank()
        guard let out, out != order else { return }
        await saveRankOrder(k, out)
        if let i = out.firstIndex(of: workId) { say("Number \(i + 1) of \(out.count)") }
    }

    /// "Place them": everything not yet in your order, one after another, the same questions as
    /// Place it each; skipped goes by its stars, swiped away stops (the rest wait at the top)
    func placeAll(_ k: Kind) async {
        guard let s = snapshot else { return }
        var order = Library.ranked(s, kind: k).placed
        let todo = Library.ranked(s, kind: k).unplaced
        var stopped = false, done = 0
        for (i, id) in todo.enumerated() {
            guard let w = work(id) else { continue }
            let out = await Rank.insert(id, into: order, in: s) { [weak self] a, b in
                guard let self, let wa = self.work(a), let wb = self.work(b) else { return .skip }
                let r = await self.askRank(wa, wb, sub: "Placing \(w.title) · \(i + 1) of \(todo.count)",
                                           skip: "Skip · place it by my rating")
                if r == .stop { stopped = true }
                return r
            }
            if stopped { break }
            if let out { order = out; done += 1 }
        }
        endRank()
        guard done > 0 else { return }
        await saveRankOrder(k, order)
        let left = todo.count - done
        say(left == 0 ? "All placed · \(order.count) \(k.plural.lowercased()) in order" : "Placed \(done) · \(left) still to place")
    }

    /// you changed its stars: it leaves its old place for the run of things at its new stars,
    /// and the same "which do you like more?" questions place it among them. Swiped away or
    /// skipped, it goes by its stars. Its pairs are asked again the next time you Sharpen.
    func rerated(_ workId: String) async {
        // the log sheet goes down first, and the change has saved
        try? await Task.sleep(for: .seconds(0.7))
        await load()
        let id = PartID(workId)?.show ?? workId
        guard let s = snapshot, let w = work(id), let score = Rank.scoreOf(s, id) else { return }
        let k = w.kind
        let order = Library.ranked(s, kind: k).placed
        guard order.contains(id) else { return }
        let key = "sharpened.\(k.rawValue)"
        let kept = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { !$0.split(separator: "|").contains(Substring(id)) }
        UserDefaults.standard.set(kept, forKey: key)
        let stars = Score.label(max(1, min(10, Int(score.rounded()))))
        let asked = await Rank.insert(id, into: order, in: s) { [weak self] a, b in
            guard let self, let wa = self.work(a), let wb = self.work(b) else { return .skip }
            return await self.askRank(wa, wb, sub: "You changed \(wa.title) to \(stars). Where does it go now?",
                                      skip: "Skip · place it by my rating")
        }
        endRank()
        var out = order
        if let asked { out = asked }
        else if let byStars = await Rank.insert(id, into: order, in: s, ask: { _, _ in .skip }) { out = byStars }
        guard out != order else { return }
        await saveRankOrder(k, out)
        if let i = out.firstIndex(of: id) { say("Now number \(i + 1) of your \(k.plural.lowercased())") }
    }

    /// up to ten questions about neighbours, the closest scores first (sharpenRank)
    func sharpen(_ k: Kind) async {
        guard let s = snapshot else { return }
        var items = Library.ranked(s, kind: k).placed
        let key = "sharpened.\(k.rawValue)"
        var asked = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        var n = 0, swaps = 0
        while n < Rank.sharpenCount, let i = Rank.sharpenNext(items, asked: asked, in: s) {
            guard let a = work(items[i]), let b = work(items[i + 1]) else { asked.insert(Rank.pairKey(items[i], items[i + 1])); continue }
            let r = await askRank(a, b, sub: "Sharpening your \(k.plural.lowercased()) · \(n + 1) of \(Rank.sharpenCount)", skip: "That's enough for now")
            if r == .skip || r == .stop { break }
            asked.insert(Rank.pairKey(items[i], items[i + 1])); n += 1
            if r == .second { items.swapAt(i, i + 1); swaps += 1 }
        }
        endRank()
        UserDefaults.standard.set(Array(asked.suffix(250)), forKey: key)
        let done = Rank.sharpenNext(items, asked: asked, in: s) == nil
        if swaps > 0 { await saveRankOrder(k, items) }
        if n == 0 && done { say("Nothing left to ask about your \(k.plural.lowercased())") }
        else if swaps > 0 { say("Moved \(swaps) \(swaps == 1 ? "thing" : "things")\(done ? " · that's all of them" : "")") }
        else if n > 0 { say("Your order held up") }
    }

    // MARK: Up next

    /// the order you dragged it into (saveOrder)
    func arrangeUpNext(_ order: [String]) async {
        guard let listId = snapshot?.upNextListId else { return }
        // only what's on the list: something you're only in the middle of has no place in it
        let on = Set(snapshot?.upNext.map(\.workId) ?? [])
        let order = order.filter { on.contains($0) }
        if var s = snapshot {
            for (i, id) in order.enumerated() { if let j = s.upNext.firstIndex(where: { $0.workId == id }) { s.upNext[j].position = i } }
            snapshot = s
        }
        do { try await service.arrangeUpNext(listId: listId, order: order) }
        catch { Haptics.nope(); say("Couldn't save the order") }
        await load()
    }
}
