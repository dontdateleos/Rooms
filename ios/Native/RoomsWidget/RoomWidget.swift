import WidgetKit
import SwiftUI

// "Your room" on the home screen and lock screen: the newest logs, and tonight's pick.

struct RoomEntry: TimelineEntry {
    let date: Date
    let snap: RoomSnapshot?
    let images: [String: UIImage]
}

extension RoomSnapshot {
    static let sample = RoomSnapshot(room: "The Pit", colour: "#F7B3CF", tonight: "Thief", tonightCover: nil,
        logs: [.init(who: "ali", title: "Past Lives", kind: "film", stars: 4.5, cover: nil),
               .init(who: "mo", title: "Disco Elysium", kind: "game", stars: 5, cover: nil),
               .init(who: "cass", title: "Outer Wilds", kind: "game", stars: 4.5, cover: nil)],
        updated: Date().timeIntervalSince1970 * 1000)
}

struct RoomProvider: TimelineProvider {
    func placeholder(in context: Context) -> RoomEntry { RoomEntry(date: Date(), snap: .sample, images: [:]) }

    func getSnapshot(in context: Context, completion: @escaping (RoomEntry) -> Void) {
        completion(RoomEntry(date: Date(), snap: load() ?? .sample, images: [:]))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RoomEntry>) -> Void) {
        let snap = load()
        Task {
            var images: [String: UIImage] = [:]
            var wanted: [String?] = [snap?.tonightCover]
            wanted += snap?.logs.prefix(3).map(\.cover) ?? []
            wanted += snap?.on?.prefix(1).map(\.cover) ?? []
            let urls: [String] = wanted.compactMap { $0 }
            for u in urls where images[u] == nil {
                if let im = await fetch(u) { images[u] = im }
            }
            let next = Date().addingTimeInterval(30 * 60)
            completion(Timeline(entries: [RoomEntry(date: Date(), snap: snap, images: images)], policy: .after(next)))
        }
    }

    private func load() -> RoomSnapshot? {
        guard let d = SharedStore.read() else { return nil }
        return try? JSONDecoder().decode(RoomSnapshot.self, from: d)
    }

    /// posters come down small, so the widget stays inside its memory budget
    private func fetch(_ s: String) async -> UIImage? {
        guard let url = URL(string: s), let (data, _) = try? await URLSession.shared.data(from: url),
              let im = UIImage(data: data), im.size.width > 0 else { return nil }
        let w: CGFloat = 180, h = w * im.size.height / im.size.width
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { _ in
            im.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
}

struct RoomWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: RoomEntry

    var body: some View {
        RoomFaces(snap: entry.snap, images: entry.images, family: family)
            .widgetGround(Look.ground)
            // the small one is one tap: the newest log's title
            .widgetURL(family == .systemMedium ? nil : entry.snap?.logs.first?.link)
    }
}

struct RoomWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RoomWidget", provider: RoomProvider()) { entry in
            RoomWidgetView(entry: entry)
        }
        .configurationDisplayName("Your room")
        .description("What your room just logged, and a tap to move on with what you're on.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
