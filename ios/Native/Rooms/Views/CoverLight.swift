import SwiftUI
import UIKit
import CoreImage
import RoomsKit

// COVER LIGHT (the owner's pick, D, with the thin lines and orange underline from E). The cover
// each tab leads with lights the top of it; the grey boxes go and covers are bigger. It's all
// behind Flags.coverLight. Ranked keeps the look it had.

/// the colours of a cover, soft enough to read over, behind the top of a tab. It sits behind the
/// tab's content and reaches up past the title and the clock, and scrolls away with them. With
/// nothing to lead on, the charcoal fan is there instead.
struct CoverLight: View {
    @Environment(AppModel.self) private var model
    var work: Work?
    var tab: Tab
    @State private var lit: Lit?

    /// how far up past the content, enough for a pull down, and how far below its top
    static let above: CGFloat = 400
    static let below: CGFloat = 480

    var body: some View {
        ZStack(alignment: .top) {
            if let work { light(work) } else { fan }
        }
        .frame(maxWidth: .infinity).frame(height: Self.above + Self.below, alignment: .top)
        .padding(.top, -Self.above)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: work?.coverURL) {
            guard let url = work?.coverURL, !StoreShots.drawn else { lit = nil; return }
            let now = await Lit.of(url)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) { lit = now }
        }
    }

    private func light(_ w: Work) -> some View {
        Color.clear
            .overlay {
                if let lit {
                    Image(uiImage: lit.image).resizable().interpolation(.high)
                        .overlay(Color.black.opacity(lit.dim))
                } else {
                    DrawnCover(work: w).blur(radius: 50).overlay(Color.black.opacity(0.62))
                }
            }
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.56), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
    }

    private var fan: some View {
        FanBanner(opened: FanBanner.launched, running: model.tab == tab, quiet: true)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.2), .init(color: .clear, location: 0.95)], startPoint: .leading, endPoint: .trailing))
            .frame(height: 310).padding(.top, Self.above - 318)
    }
}

/// a cover blurred once, small, and how much black it needs so white words read on it: a white
/// cover gets a lot, a dark one little. Kept, so a tab you come back to is lit at once.
struct Lit: @unchecked Sendable {
    var image: UIImage
    var dim: Double

    @MainActor private static var kept: [URL: Lit] = [:]

    @MainActor static func of(_ url: URL) async -> Lit? {
        if let k = kept[url] { return k }
        guard let img = await ImageStore.shared.image(url) else { return nil }
        let made = await Task.detached(priority: .userInitiated) { make(img) }.value
        if kept.count > 40 { kept.removeAll() }
        if let made { kept[url] = made }
        return made
    }

    static func make(_ img: UIImage) -> Lit? {
        guard let cg = img.cgImage, cg.width > 0, cg.height > 0 else { return nil }
        let size = CGRect(x: 0, y: 0, width: 48, height: 72)
        let small = CIImage(cgImage: cg)
            .transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(cg.width), y: size.height / CGFloat(cg.height)))
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: 9)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35]).cropped(to: size)
        let ctx = CIContext(options: [.cacheIntermediates: false])
        guard let out = ctx.createCGImage(soft, from: size) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let mean = soft.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: size)])
        ctx.render(mean, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                   format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return Lit(image: UIImage(cgImage: out), dim: dim(luma: (0.3 * Double(px[0]) + 0.59 * Double(px[1]) + 0.11 * Double(px[2])) / 255))
    }

    static func dim(luma: Double) -> Double { min(0.85, max(0.4, 1 - 0.27 / max(0.01, luma))) }
}

extension View {
    /// a tab's content with its light behind it
    @ViewBuilder func lit(by work: Work?, tab: Tab) -> some View {
        if Flags.coverLight { background(alignment: .top) { CoverLight(work: work, tab: tab) } } else { self }
    }
    /// rows that were in a grey box: straight on the page now, their covers at the page's edge
    /// (inset is the rows' own padding)
    @ViewBuilder func box(radius: CGFloat = 16, inset: CGFloat = 12) -> some View {
        if Flags.coverLight { padding(.horizontal, K.gutter - inset) } else {
            background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(K.card))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .padding(.horizontal, K.gutter)
        }
    }
    /// a post in the Feed: a thin line between them rather than a box round each
    @ViewBuilder func post(padding p: CGFloat = 16) -> some View {
        if Flags.coverLight { frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) } else { card(padding: p) }
    }
}

/// a post's title: its cover, big, with the name beside it and the score once
struct CoverLead: View {
    var work: Work?
    var score: Int?
    var part: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Poster(work: work, width: 150)
                .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                .modifier(Drift(seed: work?.id ?? ""))
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Text(work?.title ?? "").font(.fit(size: 26, weight: .bold)).foregroundStyle(.white)
                    .lineLimit(4).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                if let by { Text(by).font(.fit(size: 14)).foregroundStyle(.white.opacity(0.7)).lineLimit(2).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
                if let score {
                    (Text(Score.stars(score)).font(.fit(size: 38, weight: .bold))
                     + Text("★").font(.fit(size: 20, weight: .medium)).foregroundColor(.white.opacity(0.6)))
                        .monospacedDigit().foregroundStyle(.white).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 225)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var by: String? {
        if let part { return part }
        let s = [work?.creator?.components(separatedBy: ",").first, work?.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }
}

/// Library's three: words with an orange line under the one you're on
struct LineTabs<T: Hashable>: View {
    var all: [T]
    @Binding var on: T
    var name: (T) -> String
    @Namespace private var line

    var body: some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { t in
                Button { withAnimation(.easeOut(duration: 0.2)) { on = t } } label: {
                    Text(name(t)).font(.fit(size: 15, weight: .semibold)).foregroundStyle(t == on ? K.text : K.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if t == on { Rectangle().fill(K.orange).frame(height: 2.5).matchedGeometryEffect(id: "line", in: line) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(t == on ? .isSelected : [])
            }
        }
        .background(alignment: .bottom) { Hairline(strong: true) }
    }
}
