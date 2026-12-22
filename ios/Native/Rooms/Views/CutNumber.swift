import SwiftUI
import RoomsKit

/// A number cut out of solid blocks, a block a digit, the digit taken out so what's behind shows
/// through. Kept for the few numbers worth stopping on: your year, a milestone, the days left
/// on the month's awards. The last digit rolls down into place over a few steps when it appears.
struct CutNumber: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    var text: String
    var height: CGFloat
    var colour: Color
    /// roll the last digit in; off for pictures drawn to share
    var rolls = true
    /// the last digit counts down into place (a countdown), else up
    var down = false

    @State private var last: Int?

    var body: some View {
        let chars = Array(text)
        HStack(spacing: height * 0.06) {
            ForEach(chars.indices, id: \.self) { i in
                let isLast = i == chars.count - 1
                let shown: String = isLast && chars[i].isNumber ? String(last ?? chars[i].wholeNumberValue ?? 0) : String(chars[i])
                block(shown, rolling: isLast)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .task(id: text) { await roll() }
    }

    private func block(_ d: String, rolling: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.06, style: .continuous).fill(colour)
            Text(d)
                .font(.system(size: height * 0.86, weight: .black).italic())
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText(countsDown: true))
                .blendMode(.destinationOut)
                .offset(y: height * 0.02)
        }
        .compositingGroup()
        .frame(width: height * 0.68, height: height)
        .clipped()
    }

    /// the last digit starts a few short of where it lands and rolls down to it, slowing
    private func roll() async {
        guard rolls, !calm, let t = text.last?.wholeNumberValue else { last = nil; return }
        let steps = 5
        let start = down ? (t + steps - 1) % 10 : (t - (steps - 1) + 10) % 10
        last = start
        try? await Task.sleep(for: .milliseconds(250))
        for k in 1..<steps {
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.18 + Double(k) * 0.05)) {
                last = down ? (start - k + 10) % 10 : (start + k) % 10
            }
            try? await Task.sleep(for: .milliseconds(110 + k * 55))
        }
        last = nil
    }
}

// MARK: milestones

/// a round number of logs, met with the number cut out big (100, 250, 500, then every 500)
struct Milestone: Identifiable {
    var n: Int
    var work: Work
    var score: Int
    var id: Int { n }

    static func hit(_ count: Int) -> Bool {
        count == 100 || count == 250 || (count >= 500 && count % 500 == 0)
    }

    /// each one once a phone
    static func seen(_ n: Int) -> Bool { UserDefaults.standard.bool(forKey: "milestone.\(n)") }
    static func mark(_ n: Int) { UserDefaults.standard.set(true, forKey: "milestone.\(n)") }
}

struct MilestoneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var m: Milestone
    @State private var sharing: ShareImage?

    var body: some View {
        VStack(spacing: 0) {
            CutNumber(text: "\(m.n)", height: 112, colour: K.orange)
                .padding(.top, 34)
            Text("That's \(m.n) logged.")
                .font(.system(size: 24, weight: .bold)).foregroundStyle(K.text)
                .padding(.top, 22)
            Text(line)
                .font(K.sub).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                .padding(.top, 6).padding(.horizontal, K.gutter)
            Spacer(minLength: 18)
            HStack(spacing: 10) {
                Button("Share it") {
                    Haptics.tap()
                    let card = ShareFrame(colour: Color(hexString: "#151320"), kicker: "PRINT RUN") {
                        VStack(spacing: 18) {
                            CutNumber(text: "\(m.n)", height: 120, colour: K.orange, rolls: false)
                            Text("\(m.n) logged").font(.system(size: 30, weight: .black)).foregroundStyle(.white)
                            Text(line).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    sharing = renderShare(card, model: model).map { ShareImage(image: $0) }
                }
                .buttonStyle(PillButtonStyle())
                Button("Done") { dismiss() }.buttonStyle(GreyPillButtonStyle())
            }
            .padding(.horizontal, K.gutter).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background(K.card)
        .presentationDetents([.height(400)])
        .presentationCornerRadius(28)
        .sheet(item: $sharing) { ActivitySheet(items: [$0.image]).presentationDetents([.medium, .large]) }
    }

    private var line: String {
        let ord = m.n == 100 ? "hundredth" : "\(m.n)th"
        return m.score > 0 ? "\(m.work.title) was the \(ord). \(Score.label(m.score))." : "\(m.work.title) was the \(ord)."
    }
}
