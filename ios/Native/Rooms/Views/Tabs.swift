import SwiftUI
import RoomsKit

// A row of posters, used across the tabs. Home is in HomeTab.swift, Lists in ListsTab.swift,
// the Feed in FeedTab.swift, Library in LibraryTab.swift, You in YouViews.swift.

struct PosterRow: View {
    @Environment(AppModel.self) private var model
    var works: [Work]
    var width: CGFloat = 108

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(works) { w in
                    VStack(alignment: .leading, spacing: 6) {
                        Poster(work: w, width: width)
                        Text(w.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                        Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(K.secondary).lineLimit(1)
                    }
                    .frame(width: width)
                    .contentShape(Rectangle())
                    .onTapGesture { model.open(.title(w)) }
                }
            }
            .padding(.horizontal, K.gutter)
        }
        .scrollIndicators(.hidden)
    }
}
