import SwiftUI
import RoomsKit

/// The white and orange look (the owner's pick, NATIVE.md "Look"): the colours are K's day side,
/// and this is the rest of it. Ranked, the opening, the year in review and shared pictures keep
/// the dark one.
private struct PaperKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// whether this part of the app is in the white and orange look
    var paper: Bool {
        get { self[PaperKey.self] }
        set { self[PaperKey.self] = newValue }
    }
}

extension View {
    /// the app's own look, whatever the phone is set to
    func page(_ on: Bool = true) -> some View {
        environment(\.colorScheme, Flags.paper && on ? .light : .dark).environment(\.paper, Flags.paper && on)
    }
    /// the dark one, inside it
    func night() -> some View { page(false) }

    /// a small pill or round button that isn't the main thing to do: outlined, white on black in the dark
    func small<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(K.small)).overlay(shape.strokeBorder(K.smallEdge, lineWidth: 1.2).allowsHitTesting(false))
    }
    /// the big light letters sit closer together
    func tight(_ size: CGFloat) -> some View { modifier(Tight(size: size)) }
}

private struct Tight: ViewModifier {
    @Environment(\.paper) private var paper
    var size: CGFloat
    func body(content: Content) -> some View { content.tracking(paper ? -size * 0.04 : 0) }
}

/// Somebody's head as a small square stamp: zoomed in on the face, their ink in halftone to all
/// four edges, white eyes (Resources/Heads/headN-stamp, made by tools/head-stamps.py)
struct StampFace: View {
    var character: Blob
    var size: CGFloat
    var body: some View {
        ZStack {
            if let face = CharacterImages.head(character.head, "stamp"), let eyes = CharacterImages.head(character.head, "stampeyes") {
                Image(uiImage: face).renderingMode(.template).resizable().interpolation(.high)
                    .foregroundStyle(character.ink == 3 ? Inks.black : Color(hexString: character.inkHex))
                Image(uiImage: eyes).renderingMode(.template).resizable().interpolation(.high).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
