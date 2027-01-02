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
/// the store's screenshots (-drawn): every poster and still is the drawn one, so other
/// people's artwork stays out of the App Store listing
enum StoreShots { static var drawn = false }

struct WebImage<Placeholder: View>: View {
    var url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: Placeholder
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            // straight from memory when it's there, so a picture drawn of this view has it too
            if StoreShots.drawn {
                placeholder
            } else if let image = image ?? url.flatMap({ ImageStore.shared.cached($0) }) {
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
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(K.two(0x000000, 0xFFFFFF, 0.06, 0.08), lineWidth: 0.5))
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
            .overlay(RoundedRectangle(cornerRadius: K.posterRadius, style: .continuous).strokeBorder(K.two(0x000000, 0xFFFFFF, 0.06, 0.08), lineWidth: 0.5))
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
        if StoreShots.drawn {
            drawn
        } else {
            WebImage(url: work?.backdropURL ?? work?.coverURL) { drawn }
        }
    }
    /// a drawn cover stretched wide would print its title under the page's own
    private var drawn: some View { DrawnCover(work: work).scaleEffect(1.6).blur(radius: 30).saturation(1.3).brightness(-0.2) }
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

/// The four sizes a face comes in, and no others (the owner's call): small for stacks, the bell
/// and replies, row for posts, comments and people, card for the log sheet and room members,
/// big for someone's page and the year in review. A flat head fills its box, so these sit a step under the old clay sizes.
enum FaceSize {
    static let small: CGFloat = 20
    static let row: CGFloat = 30
    static let card: CGFloat = 44
    static let big: CGFloat = 88
}

/// whether a face is printed on the paper ground (share pictures, Your Year) rather than the
/// app's black: Paper ink turns to the art's black there, and its eyes to paper
private struct OnPaperKey: EnvironmentKey { static let defaultValue = false }
/// the ink a face is printed on, if the ground is one of them (a card on orange): a head in
/// that same ink would vanish, so it prints in black there instead
private struct GroundInkKey: EnvironmentKey { static let defaultValue: Int? = nil }
extension EnvironmentValues {
    var faceGroundInk: Int? {
        get { self[GroundInkKey.self] }
        set { self[GroundInkKey.self] = newValue }
    }
    var facesOnPaper: Bool {
        get { self[OnPaperKey.self] }
        set { self[OnPaperKey.self] = newValue }
    }
}

enum Inks {
    static let paper = Color(hex: 0xE4DCCA)
    static let black = Color(hex: 0x0D0D0D)
    static func of(_ b: Blob, onPaper: Bool, ground: Int? = nil) -> (head: Color, eyes: Color) {
        if let ground, ground == b.ink { return (black, Color(hexString: b.inkHex)) }
        if b.ink == 3 { return onPaper ? (black, paper) : (paper, black) }
        return (Color(hexString: b.inkHex), onPaper ? paper : .white)
    }
}

extension View {
    /// a head as one print: drawn whole first, so its eyes stay its own, then multiplied over
    /// whatever it overlaps. The row it stands in needs a compositingGroup of its own
    func printed() -> some View { compositingGroup().blendMode(.multiply) }
}

/// a row of people's heads, overlapping a little, the way the site's symbols do; where two
/// inks cross they darken, as printed inks would
struct FaceStack: View {
    var people: [Profile?]
    var size: CGFloat = FaceSize.small
    @Environment(\.paper) private var paper
    var body: some View {
        HStack(spacing: paper && size <= FaceSize.row ? 2 : -size * 0.28) {
            ForEach(Array(people.enumerated()), id: \.offset) { _, p in
                CharacterView(p, size: size).printed()
            }
        }
        .compositingGroup()
    }
}

/// Somebody's character: their flat, hand-cut head in its ink, at every size. The head
/// stays still; from 28pt up its eyes are alive: now and then they blink or glance aside (Life),
/// and they react to a cue or a poke. Still under Reduce Motion.
struct CharacterView: View {
    var character: Blob
    var size: CGFloat
    /// bump it to play `cueMove` (a face reacting to something)
    var cue = 0
    var cueMove: Move = .hop
    /// blinks when you poke it. Only where it stands on its own: a tap on a character inside a
    /// button (your face top right, someone's face in the Feed) must open what the button opens
    var poke = false
    /// the head itself, where a small one would be a stamp: your own, top right
    var whole = false
    private var named = false
    @Environment(\.paper) private var paper
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var mover = Mover()

    init(_ p: Profile?, size: CGFloat, cue: Int = 0, cueMove: Move = .hop, poke: Bool = false, whole: Bool = false) {
        self.character = p.map { Blob($0) } ?? Blob(profileId: nil, handle: "?", avatar: nil)
        self.size = size; self.cue = cue; self.cueMove = cueMove; self.poke = poke; self.whole = whole; self.named = true
    }
    init(character: Blob, size: CGFloat, poke: Bool = false) { self.character = character; self.size = size; self.poke = poke }

    /// below this the eyes are a couple of pixels: not worth moving
    private var alive: Bool { !calm && size >= 28 }

    /// beside someone's name in the white look they're a stamp; big ones, and the ones you
    /// choose from, are whole heads
    @ViewBuilder var body: some View {
        if paper && named && !whole && size <= FaceSize.row { StampFace(character: character, size: size) } else { living }
    }

    private var living: some View {
        headBody
        .modifier(Poke(on: poke && alive) { mover.play(.boing) })
        .onAppear { if alive { Life.shared.add(mover) } }
        .onChange(of: cue) { _, _ in if alive { mover.play(cueMove) } }
        .onDisappear { Life.shared.drop(mover) }
        .accessibilityHidden(true)
    }

    @Environment(\.facesOnPaper) private var onPaper
    @Environment(\.faceGroundInk) private var groundInk

    private var headBody: some View {
        let ink = Inks.of(character, onPaper: onPaper || paper, ground: groundInk)
        return ZStack {
            if let bare = CharacterImages.head(character.head, "bare"), let eyes = CharacterImages.head(character.head, "eyes") {
                Image(uiImage: bare).renderingMode(.template).resizable().interpolation(.high).foregroundStyle(ink.head)
                Image(uiImage: eyes).renderingMode(.template).resizable().interpolation(.high).foregroundStyle(ink.eyes)
                    .modifier(Play(t: mover.blinkT, frames: mover.twice ? Moves.blink2 : Moves.blink,
                                   anchor: UnitPoint(x: 0.5, y: character.eyeLine)))
                    .offset(x: alive ? mover.look * size * 0.03 : 0)
            } else {
                Circle().fill(ink.head)
            }
        }
        .frame(width: size, height: size)
    }
}

/// the sixteen heads (Resources/Heads: a solid "bare" layer and an "eyes" layer, both white, tinted
/// with the person's ink)
enum CharacterImages {
    private static let cache = NSCache<NSString, UIImage>()
    /// a head whole, or its "bare" (no eyes) or "eyes" layer
    static func head(_ i: Int, _ layer: String? = nil) -> UIImage? {
        let name = "head\(i)" + (layer.map { "-\($0)" } ?? "")
        if let img = cache.object(forKey: name as NSString) { return img }
        guard let path = Bundle.main.path(forResource: name, ofType: "png"), let img = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }
}

/// stills found for titles logged before we kept them, asked once each (queueWide in index.html)
@MainActor @Observable final class Stills {
    static let shared = Stills()
    private(set) var found: [String: URL] = [:]
    @ObservationIgnored private var asked: Set<String> = []

    func url(_ w: Work?) -> URL? {
        // the store's pictures use drawn covers on a blur, not a drawn still with a second title
        guard let w, !StoreShots.drawn else { return nil }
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
    /// which season or episode of it
    var part: String? = nil

    /// plain under a cover in the white look; words on a wide still stay white
    @Environment(\.paper) private var paper
    var body: some View {
        let still = Stills.shared.url(work)
        let plain = paper && still == nil
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let still {
                    WebImage(url: still) { Rectangle().fill(K.raised) }
                } else if plain {
                    K.raised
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
                } else if !plain {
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
                                .shadow(color: K.shade(0.55), radius: 14, y: 10)
                                .modifier(Drift(seed: work?.id ?? ""))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(work?.title ?? "").font(.fit(size: 24, weight: .semibold)).tight(24).foregroundStyle(plain ? K.text : .white)
                                    .lineLimit(3).multilineTextAlignment(.leading)
                                if let by = byline { Text(by).font(.fit(size: 15, weight: .medium)).foregroundStyle(plain ? K.secondary : .white.opacity(0.75)).lineLimit(1) }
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(work?.title ?? "").font(.fit(size: 24, weight: .semibold)).foregroundStyle(.white)
                                .lineLimit(2).multilineTextAlignment(.leading)
                            if let part { Text(part).font(.fit(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.75)) }
                        }
                        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                        .padding(.bottom, 6)
                    }
                    Spacer(minLength: 0)
                    if let score {
                        (Text(Score.stars(score)).font(.fit(size: 40, weight: .semibold))
                         + Text("★").font(.fit(size: 20, weight: .medium)).foregroundColor(plain ? K.text : .white.opacity(0.6)))
                            .monospacedDigit().foregroundStyle(plain ? K.text : .white)
                            .shadow(color: plain ? .clear : .black.opacity(0.4), radius: 6, y: 1)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 14).padding(.bottom, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .task(id: work?.id) { await Stills.shared.fetch(work, catalog: model.catalog, demo: model.service.isDemo) }
            .accessibilityElement(children: .combine)
    }

    private var byline: String? {
        if let part { return part }
        let s = [work?.creator?.components(separatedBy: ",").first, work?.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }
}
