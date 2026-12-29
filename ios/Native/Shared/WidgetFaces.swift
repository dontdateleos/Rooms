import SwiftUI
import WidgetKit
#if !WIDGET
import RoomsKit
#endif

// What the Home Screen widget draws. Shared so the app can show the same thing on its
// preview screen (and CI can photograph it); the widget wraps it in its timeline.

/// The app's own colours, for the widget and the lock screen.
enum Look {
    static let ground = Color(hex: "#16131C")
    static let card = Color(hex: "#1D1A25")
    static let ink = Color(hex: "#F4EDE2")
    static let mute = Color(hex: "#A099B4")
    static let orange = Color(hex: "#FF5A1F")
    static let onOrange = Color(hex: "#0D0D0D")
    static func kind(_ k: String) -> Color {
        switch k {
        case "film": return Color(hex: "#FFB36B")
        case "tv": return Color(hex: "#F5A3C7")
        case "book": return Color(hex: "#FFE86A")
        case "game": return Color(hex: "#9EF0C9")
        default: return Color(hex: "#B9A6FF")
        }
    }
}

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r, g, b: Double
        if h.count == 6 { r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255 }
        else { r = 0.97; g = 0.70; b = 0.81 }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

func starText(_ stars: Double) -> String {
    let full = Int(stars.rounded(.down)), half = stars - Double(full) >= 0.5
    return String(repeating: "★", count: full) + (half ? "½" : "")
}

/// the puzzle line only counts on the day it was made for
func todaysClue(_ s: RoomSnapshot) -> String? {
    guard let c = s.clue, let d = s.clueDay else { return nil }
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
    return d == f.string(from: Date()) ? c : nil
}

/// a cover, or a drawn one in the medium's colour while it hasn't come down
struct TilePoster: View {
    let url: String?
    let kind: String
    let title: String
    let images: [String: UIImage]
    var body: some View {
        // the frame given decides the size; a cover fills it and is cut to it
        Color.clear
            .overlay {
                if let u = url, let im = images[u] {
                    Image(uiImage: im).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Look.kind(kind)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if url.flatMap({ images[$0] }) == nil {
                    Text(title).font(.system(size: 8, weight: .heavy)).foregroundColor(Color(hex: "#151320"))
                        .lineLimit(2).padding(4)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// someone's badge, drawn by the app (the widget has no characters of its own)
struct FaceBadge: View {
    let data: Data?
    let size: CGFloat
    var body: some View {
        if let d = data, let im = UIImage(data: d) {
            Image(uiImage: im).resizable().interpolation(.high).frame(width: size, height: size)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        }
    }
}

/// "Watched E7" / "+10 pages" in orange: saved on the phone at once, sent when the app opens
struct StepButton: View {
    let on: RoomSnapshot.On
    var wide = false
    var body: some View {
        if let s = NextStep.after(on.at, kind: on.kind, lengths: on.lengths ?? []) {
            Button(intent: WatchedIntent(key: on.key, at: s.at)) {
                Text(s.label).font(.system(size: 13, weight: .heavy)).foregroundColor(Look.onOrange)
                    .lineLimit(1).minimumScaleFactor(0.8).fixedSize(horizontal: !wide, vertical: false)
                    .padding(.horizontal, 10).frame(height: 30)
                    .frame(maxWidth: wide ? .infinity : nil)
                    .background(Capsule().fill(Look.orange))
            }
            .buttonStyle(.plain)
        }
    }
}

/// The widget's faces, by size.
struct RoomFaces: View {
    let snap: RoomSnapshot?
    let images: [String: UIImage]
    let family: WidgetFamily

    var body: some View {
        if let s = snap {
            switch family {
            case .accessoryRectangular: lockView(s)
            case .systemMedium: mediumView(s)
            default: smallView(s)
            }
        } else {
            emptyView
        }
    }

    var emptyView: some View {
        VStack(alignment: .leading, spacing: 8) {
            LogoTile().frame(width: 30, height: 30)
            Spacer(minLength: 0)
            Text("Open Print Run to see your room here").font(.system(size: 13, weight: .bold)).foregroundColor(Look.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func header(_ s: RoomSnapshot) -> some View {
        HStack(spacing: 6) {
            LogoTile().frame(width: 16, height: 16)
            Text(s.room).font(.system(size: 12, weight: .heavy)).foregroundColor(Look.ink).lineLimit(1)
        }
    }

    /// the thing you're on, with its one-tap step
    func onStrip(_ on: RoomSnapshot.On, small: Bool) -> some View {
        HStack(spacing: 8) {
            TilePoster(url: on.cover, kind: on.kind, title: on.title, images: images).frame(width: 20, height: 30)
            if small {
                StepButton(on: on, wide: true)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(on.title).font(.system(size: 11, weight: .heavy)).foregroundColor(Look.ink).lineLimit(1)
                    Text(on.at ?? on.verb).font(.system(size: 10, weight: .semibold)).foregroundColor(Look.mute).lineLimit(1)
                }
                Spacer(minLength: 4)
                StepButton(on: on)
            }
        }
    }

    private func stepping(_ s: RoomSnapshot) -> RoomSnapshot.On? {
        s.on?.first { NextStep.after($0.at, kind: $0.kind, lengths: $0.lengths ?? []) != nil }
    }

    func smallView(_ s: RoomSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s)
            if let l = s.logs.first {
                HStack(alignment: .top, spacing: 8) {
                    TilePoster(url: l.cover, kind: l.kind, title: l.title, images: images).frame(width: 40, height: 60)
                        .overlay(alignment: .bottomTrailing) { FaceBadge(data: l.face, size: 22).offset(x: 8, y: 6) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.who).font(.system(size: 11, weight: .bold)).foregroundColor(Look.mute).lineLimit(1)
                        Text(l.title).font(.system(size: 13, weight: .heavy)).foregroundColor(Look.ink).lineLimit(2)
                        Text(starText(l.stars)).font(.system(size: 10)).foregroundColor(Look.orange)
                    }
                    .padding(.leading, 4)
                }
            }
            Spacer(minLength: 0)
            if let on = stepping(s) {
                onStrip(on, small: true)
            } else if let c = todaysClue(s) {
                Text("Five Clues · \(c)").font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hex: "#8FD3FF")).lineLimit(2)
            } else if let t = s.tonight {
                Text("Tonight · \(t)").font(.system(size: 11, weight: .semibold)).foregroundColor(Look.mute).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func mediumView(_ s: RoomSnapshot) -> some View {
        let on = stepping(s)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                header(s)
                Spacer()
                if on == nil, let t = s.tonight {
                    Text("Tonight · \(t)").font(.system(size: 11, weight: .semibold)).foregroundColor(Look.mute).lineLimit(1)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(s.logs.prefix(3).enumerated()), id: \.offset) { _, l in
                    Link(destination: l.link ?? URL(string: "printrun://open")!) { VStack(alignment: .leading, spacing: 3) {
                        TilePoster(url: l.cover, kind: l.kind, title: l.title, images: images)
                            .frame(height: on == nil ? 70 : 52)
                            .overlay(alignment: .bottomLeading) { FaceBadge(data: l.face, size: 22).padding(3) }
                        Text(l.title).font(.system(size: 11, weight: .heavy)).foregroundColor(Look.ink).lineLimit(1)
                        if on == nil {
                            Text(l.who).font(.system(size: 10, weight: .bold)).foregroundColor(Look.mute).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
            Spacer(minLength: 0)
            if let on {
                onStrip(on, small: false)
            } else if let c = todaysClue(s) {
                HStack(spacing: 6) {
                    Text(s.clueNo != nil ? "Five Clues #\(s.clueNo!)" : "Five Clues").font(.system(size: 11, weight: .heavy)).foregroundColor(Color(hex: "#151320"))
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Color(hex: "#8FD3FF")))
                    Text(c).font(.system(size: 11, weight: .semibold)).foregroundColor(Look.ink).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func lockView(_ s: RoomSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(s.room).font(.system(size: 12, weight: .heavy)).lineLimit(1)
            if let l = s.logs.first {
                Text("\(l.who) · \(l.title)").font(.system(size: 12)).lineLimit(1)
            }
            if let on = s.on?.first {
                Text("\(on.verb) · \(on.title)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            } else if let t = s.tonight {
                Text("Tonight · \(t)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
