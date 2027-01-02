import SwiftUI
import UIKit
import RoomsKit

/// The look (NATIVE.md, "Look"): each colour has a day side, the white and orange the app is in,
/// and a night side, the black and grey Ranked and shared pictures keep (Paper.swift). Every screen takes its colours, type and buttons from
/// here, so the look is changed in one place.
enum K {
    static func two(_ day: UInt32, _ night: UInt32, _ dayAlpha: Double = 1, _ nightAlpha: Double = 1) -> Color {
        let d = UIColor(Color(hex: day, opacity: dayAlpha)), n = UIColor(Color(hex: night, opacity: nightAlpha))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? d : n })
    }
    // grounds
    static let ground = two(0xECEAE3, 0x000000)
    /// every sheet's, day or night
    static let sheet = ground
    static let card = two(0xF8F6F1, 0x1C1C1E)
    static let raised = two(0xE2DFD6, 0x2C2C2E)
    // greys are see-through white, the same as the old ones on black, so they still read when a
    // cover lights what's behind them
    static let hairline = Flags.coverLight ? Color.white.opacity(0.17) : two(0x111010, 0x2C2C2E, 0.13)
    static let hairlineStrong = Flags.coverLight ? Color.white.opacity(0.23) : two(0x111010, 0x3A3A3C, 0.24)
    /// a box, and a round button, that let the light through
    static let panel = Flags.coverLight ? Color.white.opacity(0.11) : card
    static let glass = Flags.coverLight ? Color.white.opacity(0.17) : raised
    /// a round button on the fan
    static let plate = Flags.coverLight ? glass : two(0xF8F6F1, 0x2C2C2E)
    /// behind words that sit over something blurred
    static let veil = two(0xF8F6F1, 0x000000, 0.92, 0.55)
    /// what a cover throws on the page: softer on white
    static func shade(_ a: Double) -> Color { two(0x000000, 0x000000, a * 0.4, a) }
    // text
    static let text = two(0x111010, 0xFFFFFF)
    /// the main pill, or what's picked, and the words on it
    static let pill = two(0xFF5A1F, 0xFFFFFF)
    static let onPill = two(0x0D0D0D, 0x000000)
    /// a small pill beside it (View.small)
    static let small = two(0xFFFFFF, 0xFFFFFF, 0)
    static let smallEdge = two(0x111010, 0xFFFFFF, 1, 0)
    /// what a thin bar runs along
    static let track = two(0xD3CFC4, 0x3A3A3C)
    static let secondary = Flags.coverLight ? Color.white.opacity(0.56) : two(0x5F5D59, 0x8E8E93)
    static let tertiary = Flags.coverLight ? Color.white.opacity(0.39) : two(0x716E68, 0x636366)
    // accents
    static let orange = Color(hex: 0xFF5A1F)
    /// small orange words: a darker print on paper, where the orange is hard to read
    static let orangeText = two(0xB33407, 0xFF5A1F)
    /// words and signs on orange: ink, twice as easy to read there as white
    static let onOrange = Color(hex: 0x0D0D0D)
    /// what can't be undone
    static let red = Color(hex: 0xFF453A)
    /// "you'd likely give it"
    static let likely = two(0xB33407, 0xFFD60A)

    // type: everything on screen follows the phone's Text Size (Font.fit). Pictures you share
    // stay the size they were drawn.
    /// how much bigger than the design the phone asks for, from 1 to 1.3: past that the rows
    /// and pills run out of room
    static private(set) var textScale: CGFloat = 1
    static func fit(_ size: DynamicTypeSize) {
        let t = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        textScale = min(1.3, max(1, UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: t) / 100))
    }
    static var display: Font { .fit(size: 34, weight: .bold) }
    static var title: Font { .fit(size: 28, weight: .bold) }
    static var section: Font { .fit(size: 20, weight: .bold) }
    static var row: Font { Flags.paper ? .custom("HelveticaNeue", fixedSize: 17 * textScale) : .fit(size: 16, weight: .semibold) }
    static var sub: Font { .fit(size: 13, weight: .regular) }
    static var body: Font { .fit(size: 16, weight: .regular) }
    static var caption: Font { .fit(size: 12, weight: .semibold) }

    // shape
    static let radius: CGFloat = 14
    static let posterRadius: CGFloat = 8
    static let gutter: CGFloat = 20

    /// the kinds' own colours, for drawn covers and small marks (as Look.kind in the widget)
    static func kind(_ k: Kind) -> Color {
        switch k {
        case .film: Color(hex: 0xFFB36B)
        case .tv: Color(hex: 0xF5A3C7)
        case .book: Color(hex: 0xFFE86A)
        case .game: Color(hex: 0x9EF0C9)
        }
    }
    /// the same, as "#FFB36B", for the Lock Screen
    static func kindHex(_ k: Kind) -> String {
        switch k { case .film: "#FFB36B"; case .tv: "#F5A3C7"; case .book: "#FFE86A"; case .game: "#9EF0C9" }
    }
}

extension Font {
    /// a size from the design, at the phone's Text Size; headings grow half as fast, as Apple's do
    static func fit(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let k = size >= 26 ? 1 + (K.textScale - 1) / 2 : K.textScale
        // titles are in light Helvetica in the white look; names, buttons and small print stay the phone's
        if Flags.paper, size >= 19, weight != .regular, design == .default { return .custom("HelveticaNeue", fixedSize: size * k * 1.06) }
        return .system(size: size * k, weight: weight, design: design)
    }
    /// the phone's own font at any size: what Ranked is set in
    static func plain(size: CGFloat, weight: Font.Weight) -> Font {
        let k = size >= 26 ? 1 + (K.textScale - 1) / 2 : K.textScale
        return .system(size: size * k, weight: weight)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
    /// "#FC7E31"
    init(hexString s: String) {
        let h = s.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        self.init(hex: UInt32(h, radix: 16) ?? 0x8E8E93)
    }
}

// MARK: buttons

/// the main action: an orange pill with black text
struct PillButtonStyle: ButtonStyle {
    var wide = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.fit(size: 17, weight: .semibold))
            .foregroundStyle(K.onPill)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 50)
            .padding(.horizontal, wide ? 0 : 22)
            .background(Capsule().fill(K.pill.opacity(enabled ? 1 : 0.35)))
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: c.isPressed)
    }
}

/// the second action: a soft grey pill
struct GreyPillButtonStyle: ButtonStyle {
    var wide = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.fit(size: 17, weight: .semibold))
            .foregroundStyle(K.text)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 50)
            .padding(.horizontal, wide ? 0 : 22)
            .background(Capsule().fill(K.raised))
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: c.isPressed)
    }
}

/// a quiet text action
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.secondary)
            .opacity(c.isPressed ? 0.5 : 1)
    }
}

extension ButtonStyle where Self == PillButtonStyle { static var pill: PillButtonStyle { .init() } }
extension ButtonStyle where Self == GreyPillButtonStyle { static var greyPill: GreyPillButtonStyle { .init() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { .init() } }

// MARK: surfaces

extension View {
    /// a grey card on the black ground
    func card(padding: CGFloat = 16, ground: Color = K.card) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(ground))
    }
    func keynoteField() -> some View {
        self.font(K.body).foregroundStyle(K.text).tint(K.orange)
            .padding(.horizontal, 16).frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
    }
}

/// a 0.5pt line between rows
struct Hairline: View {
    var strong = false
    var body: some View { Rectangle().fill(strong ? K.hairlineStrong : K.hairline).frame(height: 0.5) }
}

/// "For you", "Up next": 20 bold, with an optional action on the right
struct SectionHead<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Flags.paper ? .fit(size: 23, weight: .bold) : K.section).tight(24).foregroundStyle(K.text)
            Spacer()
            trailing
        }
        .padding(.horizontal, K.gutter)
    }
}
extension SectionHead where Trailing == EmptyView {
    init(_ title: String) { self.title = title; self.trailing = EmptyView() }
}

/// a score, the one way it's written: 4½★
struct ScoreText: View {
    var score: Int
    var size: CGFloat = 15
    var colour: Color = K.text
    var body: some View {
        Text(Score.label(score)).font(.system(size: size, weight: .bold)).monospacedDigit().foregroundStyle(colour)
            .accessibilityLabel("\(Score.stars(score)) stars")
    }
}

// MARK: haptics

enum Haptics {
    /// one cover passing on the reel
    @MainActor static func tick() { reel.selectionChanged() }
    @MainActor static func ready() { reel.prepare() }
    @MainActor private static let reel = UISelectionFeedbackGenerator()
    /// a tap that changed something
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func nope() { UINotificationFeedbackGenerator().notificationOccurred(.warning); lastNope = Date() }
    /// when something last went wrong, so the toast that says so can look it (its face shakes)
    static var lastNope = Date.distantPast
}

// MARK: dates, the way the app says them

enum Said {
    /// "now", "4h", "3d", "2w", "Oct 3"
    static func ago(_ stamp: String?, now: Date = Date()) -> String {
        guard let d = Stamp.date(stamp) else { return "" }
        let s = now.timeIntervalSince(d)
        if s < 60 * 45 { return "now" }
        if s < 86400 { return "\(max(1, Int(s / 3600)))h" }
        if s < 86400 * 7 { return "\(Int(s / 86400))d" }
        if s < 86400 * 35 { return "\(Int(s / 86400 / 7))w" }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
    /// "Dec 3", or "Dec 3, 2025" from another year
    static func day(_ day: String) -> String {
        guard let d = Stamp.date(day) else { return "" }
        let same = Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: Date())
        return same ? d.formatted(.dateTime.month(.abbreviated).day()) : d.formatted(.dateTime.month(.abbreviated).day().year())
    }
    /// a day coming up: "Jan 27", with the year only when it's most of a year off
    static func ahead(_ day: String) -> String {
        guard let d = Stamp.date(day) else { return "" }
        let near = d.timeIntervalSinceNow < 300 * 86400
        return near ? d.formatted(.dateTime.month(.abbreviated).day()) : d.formatted(.dateTime.month(.abbreviated).day().year())
    }
    /// "December 2026"
    static func month(_ day: String) -> String {
        guard let d = Stamp.date(day) else { return "" }
        return d.formatted(.dateTime.month(.wide).year())
    }
}
