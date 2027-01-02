import SwiftUI
import RoomsKit

/// A run's titles as a row of covers, each with its number on a round orange badge if it's a
/// numbered run.
/// Seen ones dim; the next one you haven't logged gets an orange ring, and the row opens there.
struct RunCards: View {
    @Environment(AppModel.self) private var model
    var list: ListCard
    var snap: Snapshot
    var items: [ThemeListItem]
    var canTakeOff: (ThemeListItem) -> Bool

    var body: some View {
        let next = items.firstIndex { !snap.logged($0.workId) }
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(items.enumerated()), id: \.element.workId) { n, item in
                        if let w = model.work(item.workId) {
                            RunCard(list: list, item: item, work: w, number: n + 1, snap: snap,
                                    isNext: n == next, canTakeOff: canTakeOff(item))
                                .id(item.workId)
                        }
                    }
                }
                .padding(.vertical, 4)  // room for the ring
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, K.gutter, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear {
                if let next, next > 0 { reader.scrollTo(items[next].workId, anchor: .leading) }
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
    var isNext: Bool
    var canTakeOff: Bool

    static let width: CGFloat = 140

    var body: some View {
        let seen = snap.logged(work.id)
        let mine = snap.myScore(work.id)
        NavigationLink(value: work) {
            VStack(alignment: .leading, spacing: 6) {
                Poster(work: work, width: Self.width)
                    .opacity(seen ? 0.55 : 1)
                    .overlay(alignment: .topLeading) { if list.numbered { RunBadge(number: number, seen: seen).padding(8) } }
                    .overlay {
                        if isNext {
                            RoundedRectangle(cornerRadius: K.posterRadius + 4, style: .continuous)
                                .strokeBorder(K.orange, lineWidth: 2.5)
                                .padding(-4)
                        }
                    }
                Text(work.title).font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).lineLimit(1)
                    .padding(.top, isNext ? 2 : 0)
                Group {
                    if isNext { Text("Next").foregroundStyle(K.orangeText) }
                    else if mine > 0 { ScoreText(score: mine, size: 13, colour: K.secondary) }
                    else if seen { Text("Logged") }
                    else if snap.inUpNext(work.id) { Text("up next") }
                    else { Text([work.kind.label, work.year].compactMap { $0 }.joined(separator: " · ")) }
                }
                .font(.fit(size: 12, weight: isNext ? .semibold : .regular)).foregroundStyle(K.secondary).lineLimit(1)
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
        .accessibilityLabel("\(list.numbered ? "\(number). " : "")\(work.title)\(isNext ? ", next" : seen ? ", seen" : "")")
    }
}

/// the round number on a cover: orange, or outlined once you've seen it
struct RunBadge: View {
    var number: Int
    var seen: Bool
    var body: some View {
        Text(String(format: "%02d", number))
            .font(.system(size: 13, weight: .heavy)).monospacedDigit()
            .foregroundStyle(seen ? K.orange : K.onOrange)
            .frame(width: 30, height: 30)
            .background(Circle().fill(seen ? Color.black.opacity(0.85) : K.orange))
            .overlay(Circle().strokeBorder(K.orange, lineWidth: seen ? 1.5 : 0))
            .accessibilityHidden(true)
    }
}

/// the number at the start of a run's row: orange, grey once seen; a dot when it isn't numbered
struct RunNumber: View {
    var number: Int
    var seen: Bool
    var numbered = true
    var body: some View {
        let colour = seen ? K.two(0xA09C93, 0x48484A) : K.orange
        Group {
            if numbered { Text("\(number)").font(.system(size: 17, weight: .heavy)).monospacedDigit().foregroundStyle(colour) }
            else { Circle().fill(colour).frame(width: 7, height: 7).accessibilityHidden(true) }
        }
        .frame(width: 24)
    }
}
