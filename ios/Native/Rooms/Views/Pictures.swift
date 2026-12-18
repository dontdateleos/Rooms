import SwiftUI
import UIKit
import RoomsKit

/// Covers and stills: fetched once, kept in memory and on disk (URLCache), so scrolling back
/// never fetches again.
actor ImageStore {
    static let shared = ImageStore()
    nonisolated(unsafe) private let memory = NSCache<NSURL, UIImage>()  // NSCache is thread safe
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 300 << 20, directory: nil)
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()
    private var running: [URL: Task<UIImage?, Never>] = [:]

    nonisolated func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    func image(_ url: URL) async -> UIImage? {
        if let i = memory.object(forKey: url as NSURL) { return i }
        if let t = running[url] { return await t.value }
        let t = Task<UIImage?, Never> { [session] in
            guard let got = try? await session.data(from: url),
                  (got.1 as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                  let img = UIImage(data: got.0) else { return nil }
            return img.preparingForDisplay() ?? img
        }
        running[url] = t
        let img = await t.value
        running[url] = nil
        if let img { memory.setObject(img, forKey: url as NSURL) }
        return img
    }
}

/// a picture from the web, with what to show until (or unless) it arrives
struct WebImage<Placeholder: View>: View {
    var url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: Placeholder
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let c = ImageStore.shared.cached(url) { image = c; return }
            image = await ImageStore.shared.image(url)
        }
    }
}

/// a cover at 2:3; drawn in the kind's colours (or the demo's) with the title when there's
/// no picture, the way demo.js draws them
struct Poster: View {
    var work: Work?
    var width: CGFloat
    var radius: CGFloat = K.posterRadius

    var body: some View {
        WebImage(url: work?.coverURL) { DrawnCover(work: work) }
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
            .modifier(ZoomSource(id: work?.id))
            .accessibilityLabel(work?.title ?? "")
    }
}

/// a cover that takes the width it's offered (grids), at 2:3
struct FlexPoster: View {
    var work: Work?
    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay { WebImage(url: work?.coverURL) { DrawnCover(work: work) } }
            .clipShape(RoundedRectangle(cornerRadius: K.posterRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: K.posterRadius, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
            .modifier(ZoomSource(id: work?.id))
            .accessibilityLabel(work?.title ?? "")
    }
}

struct DrawnCover: View {
    var work: Work?
    var body: some View {
        let cols = work?.demoColours?.map { Color(hexString: $0) }
        let base = work.map { K.kind($0.kind) } ?? K.raised
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: cols ?? [base, base.opacity(0.7)], startPoint: .top, endPoint: UnitPoint(x: 0.4, y: 1))
                Text(work?.title ?? "")
                    .font(.system(size: max(9, g.size.width * 0.095), weight: .heavy))
                    .foregroundStyle(Color(hex: 0x151320).opacity(0.92))
                    .lineLimit(3)
                    .padding(g.size.width * 0.08)
            }
        }
    }
}

/// a wide still: the work's backdrop, else its cover filling the space
struct Still: View {
    var work: Work?
    var body: some View {
        WebImage(url: work?.backdropURL ?? work?.coverURL) { DrawnCover(work: work) }
    }
}

/// a tap that boings a character, added only where it's wanted (a gesture on a button's
/// label wins over the button, even a simultaneous one)
struct Poke: ViewModifier {
    var on: Bool
    var action: () -> Void
    func body(content: Content) -> some View {
        if on { content.onTapGesture(perform: action) } else { content }
    }
}

/// Somebody's character. Small (under 100pt) it's a badge: a circle in their colour, the
/// character sat in it and out over the top with a white edge. On your page and someone's page
/// it stands in its coloured box, top and sides out over the edge above half way (blobSVG and
/// BLOB_BOX in index.html). Alive, as the web's are: the box
/// pops up and the character rises out of it, breathes from its feet, blinks, now and then
/// hops, wiggles, squishes or peeks (Life), and boings when you poke it. Still under Reduce Motion.
struct CharacterView: View {
    var character: Blob
    var size: CGFloat
    /// bump it to play `cueMove` (a face reacting to something)
    var cue = 0
    var cueMove: Move = .hop
    /// boings when you poke it. Only where it stands on its own: a tap on a character inside a
    /// button (your face top right, someone's face in the Feed) must open what the button opens
    var poke = false
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var mover = Mover()
    @State private var boxT = 0.0
    @State private var riseT = 0.0
    @State private var breathT = 0.0

    init(_ p: Profile?, size: CGFloat, cue: Int = 0, cueMove: Move = .hop, poke: Bool = false) {
        self.character = p.map { Blob($0) } ?? Blob(profileId: nil, handle: "?", avatar: nil)
        self.size = size; self.cue = cue; self.cueMove = cueMove; self.poke = poke
    }
    init(character: Blob, size: CGFloat, poke: Bool = false) { self.character = character; self.size = size; self.poke = poke }

    private var alive: Bool { !calm && size >= 20 }

    /// the small ones (everywhere but your page and someone's page) wear the badge
    private var badge: Bool { size < 100 }

    var body: some View {
        Group { if badge { badgeBody } else { standing } }
        .modifier(Poke(on: poke && alive) { mover.play(.boing) })
        .onAppear(perform: wake)
        .onChange(of: cue) { _, _ in if alive { mover.play(cueMove) } }
        .onDisappear {
            Life.shared.drop(mover)
            // a value set with no animation is what stops a repeating one
            var off = Transaction(); off.disablesAnimations = true
            withTransaction(off) { breathT = 0 }
        }
        .accessibilityHidden(true)
    }

    /// A plain circle in their box colour with the whole character sat in it: below half way
    /// it's kept inside the circle, above it the character comes out over the edge with a white
    /// sticker edge round just that part (no ring on the circle). Every picture the same size.
    private var badgeBody: some View {
        let w = size * 0.882                       // the character's picture
        let pad = w * CharacterImages.edgePad      // the white edge round it
        return ZStack(alignment: .topLeading) {
            Circle()
                .fill(Color(hexString: character.boxHex))
                .frame(width: size, height: size)
                .modifier(Play(t: mover.giveT, frames: Moves.give, unit: size, anchor: .bottom))
                .modifier(Play(t: boxT, frames: Moves.inflate, unit: size, anchor: .bottom))
            if let img = CharacterImages.edged(character.imageName) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: img).resizable().interpolation(.high)
                        .frame(width: w + pad * 2, height: w + pad * 2)
                    if let eyes = Eyes.of(character) {
                        Lids(eyes: eyes, k: w / 90, t: mover.blinkT, twice: mover.twice)
                            .offset(x: pad, y: pad)
                    }
                }
                .frame(width: w + pad * 2, height: w + pad * 2, alignment: .topLeading)
                .modifier(Play(t: mover.moveT, frames: mover.move.frames, unit: size, anchor: .bottom))
                .modifier(Play(t: breathT, frames: Moves.breathe, unit: size, anchor: .bottom))
                .modifier(Play(t: riseT, frames: Moves.rise, unit: size, anchor: .bottom))
                .offset(x: size * 0.059 - pad, y: size * 0.1 - pad)
                .frame(width: size, height: size, alignment: .topLeading)
                .mask(alignment: .topLeading) { BadgeCut().frame(width: size, height: size) }
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .compositingGroup()
        .shadow(color: .black.opacity(size >= 24 ? 0.4 : 0), radius: size * 0.05, y: size * 0.035)
    }

    /// your page and someone's page: the character standing in its box (BLOB_BOX)
    private var standing: some View {
        let k = size / 100
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22 * k, style: .continuous)
                .fill(Color(hexString: character.boxHex))
                .frame(width: 84 * k, height: 78 * k)
                .modifier(Play(t: mover.giveT, frames: Moves.give, unit: size, anchor: .bottom))
                .modifier(Play(t: boxT, frames: Moves.inflate, unit: size, anchor: .bottom))
                .offset(x: 8 * k, y: 22 * k)
            if let img = CharacterImages.image(character.imageName) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: img).resizable().interpolation(.high)
                    if let eyes = Eyes.of(character) {
                        Lids(eyes: eyes, k: k, t: mover.blinkT, twice: mover.twice)
                    }
                }
                .frame(width: 90 * k, height: 90 * k)
                .modifier(Play(t: mover.moveT, frames: mover.move.frames, unit: size, anchor: .bottom))
                .modifier(Play(t: breathT, frames: Moves.breathe, unit: size, anchor: .bottom))
                .modifier(Play(t: riseT, frames: Moves.rise, unit: size, anchor: .bottom))
                .padding(.leading, 5 * k).padding(.top, 10 * k)
                .frame(width: size, height: size, alignment: .topLeading)
                .mask(alignment: .topLeading) { BlobBox().frame(width: size, height: size) }
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }

    private func wake() {
        guard alive else { boxT = 1; riseT = 1; return }
        Life.shared.add(mover)
        if riseT == 0 {
            withAnimation(.linear(duration: 0.7)) { boxT = 1 }
            withAnimation(.linear(duration: 0.9).delay(0.11)) { riseT = 1 }
        }
        // breathing only where it shows: at a small size it's under a pixel
        if size >= 34 {
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false).delay(1 + Double.random(in: 0..<2))) { breathT += 1 }
        }
    }
}

/// the cut that keeps the character inside its box below half way up (BLOB_BOX), on a 100 grid
struct BlobBox: Shape {
    func path(in r: CGRect) -> Path {
        let k = r.width / 100
        var p = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        p.move(to: pt(-20, -40)); p.addLine(to: pt(120, -40)); p.addLine(to: pt(120, 60)); p.addLine(to: pt(92, 60))
        p.addArc(tangent1End: pt(92, 100), tangent2End: pt(70, 100), radius: 22 * k)
        p.addArc(tangent1End: pt(8, 100), tangent2End: pt(8, 78), radius: 22 * k)
        p.addLine(to: pt(8, 60)); p.addLine(to: pt(-20, 60)); p.closeSubpath()
        return p
    }
}

/// the badge's cut: the circle, and everything above half way (where the character comes out)
struct BadgeCut: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(ellipseIn: r)
        p.addRect(CGRect(x: r.minX - r.width * 0.3, y: r.minY - r.height * 0.4, width: r.width * 1.6, height: r.height * 0.9))
        return p
    }
}

/// the 48 character pictures, from the web app's own icons/blob folder (copied in by project.yml)
enum CharacterImages {
    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ name: String) -> UIImage? {
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let path = Bundle.main.path(forResource: name, ofType: "webp", inDirectory: "blob"),
              let img = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }

    /// how far the white edge reaches, as a share of the picture's width
    static let edgePad: CGFloat = 0.05

    /// the picture with a white sticker edge round it, padded by edgePad on every side;
    /// made once per character: white copies of it nudged out in a circle, it on top
    static func edged(_ name: String) -> UIImage? {
        let key = (name + "+edge") as NSString
        if let i = cache.object(forKey: key) { return i }
        guard let img = image(name) else { return nil }
        let side = img.size.width
        let pad = side * edgePad, r = pad * 0.92
        let out = CGSize(width: side + pad * 2, height: side + pad * 2)
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = img.scale
        let white = img.withTintColor(.white, renderingMode: .alwaysOriginal)
        let edged = UIGraphicsImageRenderer(size: out, format: fmt).image { _ in
            for i in 0..<24 {
                let a = Double(i) / 24 * 2 * .pi
                white.draw(in: CGRect(x: pad + r * cos(a), y: pad + r * sin(a), width: side, height: side))
            }
            white.draw(in: CGRect(x: pad, y: pad, width: side, height: side))
            img.draw(in: CGRect(x: pad, y: pad, width: side, height: side))
        }
        cache.setObject(edged, forKey: key)
        return edged
    }
}

/// stills found for titles logged before we kept them, asked once each (queueWide in index.html)
@MainActor @Observable final class Stills {
    static let shared = Stills()
    private(set) var found: [String: URL] = [:]
    @ObservationIgnored private var asked: Set<String> = []

    func url(_ w: Work?) -> URL? {
        guard let w else { return nil }
        return w.backdropURL ?? found[w.id]
    }

    /// films, shows and games that came without a still go and get one
    func fetch(_ w: Work?, catalog: Catalog, demo: Bool) async {
        guard let w, !demo, w.kind != .book, !w.isPart, w.meta?["backdrop"] == nil, !asked.contains(w.id) else { return }
        asked.insert(w.id)
        guard let b = await catalog.backdrop(w), !b.isEmpty else { return }
        var m = w; m.meta = .object(["backdrop": .string(b)])
        if let u = m.backdropURL { found[w.id] = u }
    }
}

/// A review's lead (stillHTML in index.html): the title's wide still at 16:9 with its name
/// over the bottom and the score once, big; a book, or anything without a still, sits its
/// cover on a blurred, darkened copy of itself, the name beside it.
struct FeedLead: View {
    @Environment(AppModel.self) private var model
    var work: Work?
    var score: Int?

    var body: some View {
        let still = Stills.shared.url(work)
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let still {
                    WebImage(url: still) { Rectangle().fill(K.raised) }
                } else {
                    WebImage(url: work?.coverURL) { DrawnCover(work: work) }
                        .scaleEffect(1.6)
                        .blur(radius: 30)
                        .saturation(1.35)
                        .brightness(-0.3)
                }
            }
            .overlay {
                if still != nil {
                    LinearGradient(stops: [.init(color: .clear, location: 0.36), .init(color: .black.opacity(0.85), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black.opacity(0.4), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay(alignment: .topLeading) {
                if still == nil {
                    GeometryReader { g in
                        let h = g.size.height - 28
                        HStack(alignment: .top, spacing: 13) {
                            Poster(work: work, width: h / 1.5, radius: 4)
                                .shadow(color: .black.opacity(0.55), radius: 14, y: 10)
                                .modifier(Drift(seed: work?.id ?? ""))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(work?.title ?? "").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                                    .lineLimit(3).multilineTextAlignment(.leading)
                                if let by = byline { Text(by).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
                            }
                            .padding(.top, 2)
                        }
                        .padding(14)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    if still != nil {
                        Text(work?.title ?? "").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                            .lineLimit(2).multilineTextAlignment(.leading)
                            .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                            .padding(.bottom, 6)
                    }
                    Spacer(minLength: 0)
                    if let score {
                        (Text(Score.stars(score)).font(.system(size: 40, weight: .semibold))
                         + Text("★").font(.system(size: 20, weight: .medium)).foregroundColor(.white.opacity(0.6)))
                            .monospacedDigit().foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 1)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 14).padding(.bottom, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .task(id: work?.id) { await Stills.shared.fetch(work, catalog: model.catalog, demo: model.service.isDemo) }
            .accessibilityElement(children: .combine)
    }

    private var byline: String? {
        let s = [work?.creator?.components(separatedBy: ",").first, work?.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }
}
