import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

/// "Watched E7": one tap on the lock screen, no unlocking (iOS 17 and later)
struct WatchedButton: View {
    let key: String
    let next: String?
    /// "S1 E7" reads as "E7" on the button
    var label: String {
        "Watched " + (next ?? "").replacingOccurrences(of: #"^S\d+\s*"#, with: "", options: .regularExpression)
    }
    var body: some View {
        if #available(iOS 17.0, *) {
            if let next = next, !next.isEmpty {
                Button(intent: WatchedIntent(key: key, at: next)) {
                    Text(label)
                    .font(.system(size: 14, weight: .heavy)).foregroundColor(Look.onOrange)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Capsule().fill(Look.orange))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// "Watching now" on the lock screen and in the Dynamic Island: what you're in the middle of,
// how far through, and how long since you picked it up.

struct NowLockView: View {
    let attrs: NowAttributes
    let state: NowAttributes.ContentState
    var started: Date { Date(timeIntervalSince1970: attrs.started / 1000) }

    var body: some View {
        HStack(spacing: 14) {
            LogoTile().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(attrs.verb.uppercased()).font(.system(size: 11, weight: .bold)).foregroundColor(Look.mute)
                Text(attrs.title).font(.system(size: 17, weight: .heavy)).foregroundColor(Look.ink).lineLimit(1)
                if state.progress >= 0 {
                    ProgressView(value: min(1, max(0, state.progress))).tint(Look.orange)
                }
                HStack {
                    if !state.detail.isEmpty { Text(state.detail) }
                    Spacer()
                    // a clock for tonight's film; a show you've been on for days says since when
                    if Date().timeIntervalSince(started) < 86400 {
                        Text(timerInterval: started...Date.distantFuture, countsDown: false).monospacedDigit()
                            .multilineTextAlignment(.trailing).frame(maxWidth: 80, alignment: .trailing)
                    } else {
                        Text("since \(started.formatted(.dateTime.day().month(.abbreviated)))")
                    }
                }
                .font(.system(size: 12, weight: .semibold)).foregroundColor(Look.mute)
            }
            WatchedButton(key: attrs.key, next: state.next)
        }
        .padding(16)
    }
}

struct NowLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowAttributes.self) { ctx in
            NowLockView(attrs: ctx.attributes, state: ctx.state)
                .activityBackgroundTint(Look.ground)
                .activitySystemActionForegroundColor(Look.ink)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LogoTile().frame(width: 36, height: 36).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.attributes.verb).font(.system(size: 11, weight: .bold)).foregroundColor(Look.mute)
                        Text(ctx.attributes.title).font(.system(size: 16, weight: .heavy)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !ctx.state.detail.isEmpty {
                        Text(ctx.state.detail).font(.system(size: 12, weight: .semibold)).foregroundColor(Look.mute).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        if ctx.state.progress >= 0 {
                            ProgressView(value: min(1, max(0, ctx.state.progress))).tint(Look.orange)
                        }
                        Spacer(minLength: 0)
                        WatchedButton(key: ctx.attributes.key, next: ctx.state.next)
                    }
                }
            } compactLeading: {
                LogoTile().frame(width: 20, height: 20)
            } compactTrailing: {
                if ctx.state.progress >= 0 {
                    Text("\(Int((ctx.state.progress * 100).rounded()))%").font(.system(size: 12, weight: .bold)).monospacedDigit()
                } else if !ctx.state.detail.isEmpty {
                    Text(ctx.state.detail.components(separatedBy: " ").last ?? "").font(.system(size: 12, weight: .bold)).monospacedDigit()
                } else {
                    Text(timerInterval: Date(timeIntervalSince1970: ctx.attributes.started / 1000)...Date.distantFuture, countsDown: false)
                        .monospacedDigit().font(.system(size: 12, weight: .bold)).frame(maxWidth: 46)
                }
            } minimal: {
                LogoTile().frame(width: 18, height: 18)
            }
            .keylineTint(Color(hex: ctx.attributes.colour))
        }
    }
}
