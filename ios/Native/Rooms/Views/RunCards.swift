import SwiftUI
import UIKit
import RoomsKit

/// A run's titles as a row of covers, each with its number in the run, in a tab tinted from its
/// own cover. Opens at the first one you haven't logged.
struct RunCards: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var snap: Snapshot
    var items: [ThemeListItem]
    var canTakeOff: (ThemeListItem) -> Bool

    var body: some View {
        let next = items.firstIndex { !snap.logged($0.workId) } ?? 0
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.element.workId) { n, item in
                        if let w = model.work(item.workId) {
                            RunCard(list: list, item: item, work: w, number: n + 1, snap: snap, canTakeOff: canTakeOff(item))
                                .id(item.workId)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, K.gutter, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear {
                if next > 0 { reader.scrollTo(items[next].workId, anchor: .leading) }
            }
        }
    }
}

struct RunCard: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var item: ThemeListItem
    var work: Work
    var number: Int
    var snap: Snapshot
    var canTakeOff: Bool

    static let width: CGFloat = 150

    var body: some View {
        let mine = snap.myScore(work.id)
        NavigationLink(value: work) {
            VStack(alignment: .leading, spacing: 6) {
                Poster(work: work, width: Self.width)
                    .overlay(alignment: .topLeading) { RunNumber(work: work, number: number, big: true).padding(8) }
                Text(work.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                Group {
                    if mine > 0 { ScoreText(score: mine, size: 13, colour: K.secondary) }
                    else if snap.logged(work.id) { Text("Logged") }
                    else if snap.inUpNext(work.id) { Text("up next") }
                    else { Text([work.kind.label, work.year].compactMap { $0 }.joined(separator: " · ")) }
                }
                .font(.system(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
            }
            .frame(width: Self.width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canTakeOff {
                Button(role: .destructive) { Task { await model.removeFromList(list, work.id) } } label: {
                    Label(list.owner == snap.me.id ? "Take it off" : "Take mine off", systemImage: "minus.circle")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(number). \(work.title)")
    }
}

/// a numbered square for the rows under the cards, in the same tone
struct RunNumber: View {
    var work: Work
    var number: Int
    var big = false
    var body: some View {
        let t = CoverTints.shared.tone(work)
        Text(String(format: "%02d", number))
            .font(.system(size: big ? 16 : 14, weight: .bold)).monospacedDigit()
            .foregroundStyle(t.tabText)
            .frame(width: big ? 38 : 34, height: big ? 28 : 24)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(t.tab))
            .task(id: work.id) { await CoverTints.shared.load(work) }
    }
}

// MARK: tones

/// the four colours a card is drawn in, all from one hue
struct CoverTone: Equatable {
    var ground: Color, text: Color, muted: Color, tab: Color, tabText: Color

    init(hue h: Double, saturation s0: Double) {
        let s = min(max(s0, 0), 1)
        if s < 0.08 {  // a grey cover gets a grey card
            ground = Color(hue: 0, saturation: 0, brightness: 0.17)
            text = .white; muted = Color(white: 0.68)
            tab = Color(white: 0.86); tabText = Color(white: 0.1)
        } else {
            let tint = min(s, 0.42)
            ground = Color(hue: h, saturation: tint * 0.85, brightness: 0.30)
            text = Color(hue: h, saturation: 0.08, brightness: 0.97)
            muted = Color(hue: h, saturation: 0.2, brightness: 0.76)
            tab = Color(hue: h, saturation: min(0.28, tint), brightness: 0.9)
            tabText = Color(hue: h, saturation: 0.45, brightness: 0.16)
        }
    }

    init(_ c: UIColor) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        self.init(hue: Double(h), saturation: Double(s))
    }
}

/// Each title's tone, worked out once from its cover (or the demo's drawn colours, or the
/// kind's, until the cover is in).
@MainActor @Observable final class CoverTints {
    static let shared = CoverTints()
    private(set) var tones: [String: CoverTone] = [:]
    @ObservationIgnored private var asked: Set<String> = []

    func tone(_ w: Work) -> CoverTone {
        if let t = tones[w.id] { return t }
        if let c = w.demoColours?.first { return CoverTone(UIColor(Color(hexString: c))) }
        return CoverTone(UIColor(K.kind(w.kind)))
    }

    func load(_ w: Work) async {
        guard !asked.contains(w.id), !StoreShots.drawn, let url = w.coverURL else { return }
        asked.insert(w.id)
        guard let img = await ImageStore.shared.image(url) else { asked.remove(w.id); return }
        let colour = await Task.detached(priority: .utility) { Self.average(img) }.value
        if let colour { tones[w.id] = CoverTone(colour) }
    }

    /// the cover's colour, leaning to its colourful pixels so a dark poster with one red title
    /// comes out red, not black
    nonisolated static func average(_ img: UIImage) -> UIColor? {
        guard let cg = img.cgImage else { return nil }
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var r = 0.0, g = 0.0, b = 0.0, wsum = 0.0, plain = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let pr = Double(px[i]) / 255, pg = Double(px[i + 1]) / 255, pb = Double(px[i + 2]) / 255
            let mx = max(pr, pg, pb), mn = min(pr, pg, pb)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let w = sat * mx + 0.02
            r += pr * w; g += pg * w; b += pb * w; wsum += w
            plain += sat
        }
        guard wsum > 0 else { return nil }
        let c = UIColor(red: r / wsum, green: g / wsum, blue: b / wsum, alpha: 1)
        // mostly grey: keep it grey
        if plain / Double(n * n) < 0.06 { return UIColor(white: 0.5, alpha: 1) }
        return c
    }
}
