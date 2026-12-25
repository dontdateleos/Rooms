import SwiftUI
import WidgetKit
import RoomsKit

/// The Home Screen widget as the app would hand it over, drawn by the same views the widget
/// uses (Shared/WidgetFaces.swift). Only CI opens it (`-screen widgets`), to photograph it.
struct WidgetGallery: View {
    @Environment(AppModel.self) private var model
    @State private var images: [String: UIImage] = [:]

    var body: some View {
        let snap = model.snapshot.flatMap { model.widgetSnapshot($0) }
        VStack(spacing: 22) {
            Text("Home Screen").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                .padding(.top, 70)
            // the store's picture goes without the empty one, so the wide one leads
            if StoreShots.drawn { tile(snap, .systemMedium).frame(width: 338, height: 158) }
            HStack(spacing: 22) {
                tile(snap, .systemSmall).frame(width: 158, height: 158)
                // before you've opened the app
                if !StoreShots.drawn { tile(nil, .systemSmall).frame(width: 158, height: 158) }
            }
            .frame(width: 338, alignment: .leading)
            if !StoreShots.drawn { tile(snap, .systemMedium).frame(width: 338, height: 158) }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [Color(hex: "#3A2A55"), Color(hex: "#1B2B4A"), Color(hex: "#0E1626")],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .task(id: snap?.logs.count ?? 0) { await fetch(snap) }
    }

    private func tile(_ s: RoomSnapshot?, _ f: WidgetFamily) -> some View {
        RoomFaces(snap: s, images: images, family: f)
            .padding(16)
            .background(Look.ground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func fetch(_ s: RoomSnapshot?) async {
        // the store's pictures keep other people's artwork out
        guard !StoreShots.drawn else { return }
        let urls = ((s?.logs.map(\.cover) ?? []) + (s?.on?.map(\.cover) ?? [])).compactMap { $0 }
        for u in urls where images[u] == nil {
            guard let url = URL(string: u), let (d, _) = try? await URLSession.shared.data(from: url),
                  let im = UIImage(data: d) else { continue }
            images[u] = im
        }
    }
}
