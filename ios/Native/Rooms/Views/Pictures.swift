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

/// Somebody's character: the blob standing in its coloured box, top and sides out over the
/// edge above half way (blobSVG and BLOB_BOX in index.html).
struct CharacterView: View {
    var character: Blob
    var size: CGFloat

    init(_ p: Profile?, size: CGFloat) {
        self.character = p.map { Blob($0) } ?? Blob(profileId: nil, handle: "?", avatar: nil)
        self.size = size
    }
    init(character: Blob, size: CGFloat) { self.character = character; self.size = size }

    var body: some View {
        let k = size / 100
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22 * k, style: .continuous)
                .fill(Color(hexString: character.boxHex))
                .frame(width: 84 * k, height: 78 * k)
                .offset(x: 8 * k, y: 22 * k)
            if let img = CharacterImages.image(character.imageName) {
                Image(uiImage: img).resizable().interpolation(.high)
                    .frame(width: 90 * k, height: 90 * k)
                    .padding(.leading, 5 * k).padding(.top, 10 * k)
                    .frame(width: size, height: size, alignment: .topLeading)
                    .mask(alignment: .topLeading) { BlobBox().frame(width: size, height: size) }
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .accessibilityHidden(true)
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
}
