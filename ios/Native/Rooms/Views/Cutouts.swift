import SwiftUI
import RoomsKit

/// one of Print Run's cut-out symbols (tools/symbols), tinted like text
struct Cut: View {
    var name: String
    var size: CGFloat = 18
    var body: some View {
        Image("sym-" + name).resizable().renderingMode(.template).interpolation(.high)
            .aspectRatio(contentMode: .fit).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// a reason's symbol, if it has one, then its words
struct ReasonLabel: View {
    var reason: String
    var size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.32) {
            if let s = Symbols.reason(reason) { Cut(name: s, size: size * 1.25) }
            Text(reason)
        }
    }
}
