import SwiftUI
import UIKit
import RoomsKit

/// Logging in one move from wherever you are: hold the + for what you're on, or press the app
/// icon on the Home Screen. Both come down to the same three things: move on one step
/// ("Watched E7", "+10 pages"), say you've finished it, or search.
extension AppModel {
    /// what you're on, newest first (Home's "On the go")
    var onTheGo: [(now: Now, work: Work)] {
        guard let s = snapshot else { return [] }
        return s.nows.filter { $0.userId == s.me.id && !PartID.isPart($0.workId) }
            .sorted { ($0.updatedAt ?? $0.startedOn ?? "") > ($1.updatedAt ?? $1.startedOn ?? "") }
            .compactMap { n in (n.work ?? s.work(n.workId)).map { (n, $0) } }
    }

    /// the next step on it, knowing where its seasons end once they've been found
    func nextStep(_ n: Now, _ w: Work) -> NextStep? {
        NextStep.after(n.at, kind: w.kind.rawValue, lengths: seasonLengths(SeasonsOf.shared.of(w)))
    }

    /// one step on, and says so
    func step(_ w: Work, _ s: NextStep) async {
        guard await startNow(w, at: s.at) else { return }
        Haptics.done()
        say(w.kind == .tv ? "\(s.label) · \(w.title)" : "Up to \(s.at.replacingOccurrences(of: "p. ", with: "page ")) · \(w.title)")
    }

    // MARK: the app icon's quick actions

    /// what pressing the app icon offers: a step on for the two things you're nearest, and search
    func quickActions() {
        var items: [UIApplicationShortcutItem] = []
        for (n, w) in onTheGo.prefix(2) {
            guard let s = nextStep(n, w) else { continue }
            items.append(UIApplicationShortcutItem(
                type: QuickAction.step, localizedTitle: s.label, localizedSubtitle: w.title,
                icon: UIApplicationShortcutIcon(systemImageName: w.kind == .tv ? "checkmark.circle" : "book"),
                userInfo: ["key": w.id as NSString, "at": s.at as NSString]))
        }
        items.append(UIApplicationShortcutItem(
            type: QuickAction.log, localizedTitle: "Log something", localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(systemImageName: "plus"), userInfo: nil))
        UIApplication.shared.shortcutItems = items
    }

    /// a quick action the app was opened with
    func takeQuick() async {
        guard phase == .ready, let item = QuickAction.pending else { return }
        QuickAction.pending = nil
        switch item.type {
        case QuickAction.step:
            guard let key = item.userInfo?["key"] as? String, let at = item.userInfo?["at"] as? String,
                  let w = work(key) ?? snapshot?.myNow(key)?.work else { return }
            await step(w, NextStep(label: item.localizedTitle, at: at))
        default:
            open(.search)
        }
    }
}

/// carries a pressed quick action from UIKit to the model
enum QuickAction {
    static let step = "step"
    static let log = "log"
    static let came = Notification.Name("quickAction")
    @MainActor static var pending: UIApplicationShortcutItem?

    @MainActor static func arrive(_ item: UIApplicationShortcutItem) {
        pending = item
        NotificationCenter.default.post(name: came, object: nil)
    }
}

/// SwiftUI hands quick actions to a scene delegate, so we give it one
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { Task { @MainActor in QuickAction.arrive(item) } }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in QuickAction.arrive(shortcutItem) }
        completionHandler(true)
    }
}

/// What holding the + offers: for each thing you're on, a step on and "Finished it"; then search.
struct PlusMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(Array(model.onTheGo.prefix(3)), id: \.work.id) { item in
            let n = item.now, w = item.work
            Section(w.title) {
                if let s = model.nextStep(n, w) {
                    Button(s.label, systemImage: w.kind == .tv ? "checkmark.circle" : "book") {
                        Task { await model.step(w, s) }
                    }
                }
                Button("Finished it", systemImage: "flag.checkered") { model.openLog(LogTarget(work: w)) }
            }
        }
        Button("Search to log something", systemImage: "magnifyingglass") { model.open(.search) }
    }
}
