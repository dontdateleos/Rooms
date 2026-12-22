import UIKit
import Security
import UniformTypeIdentifiers
import UserNotifications

// "Rooms" in the share sheet: share from Netflix, a browser or anywhere with a link or a name,
// and it's waiting to log the next time Rooms opens. A share extension can't open its app, so
// it keeps what was shared in the keychain the app already shares with the widget, says so,
// and, if notifications are on, leaves one to tap.

/// what was shared, until the app takes it
private enum ShareQueue {
    static let group = "M6AXSFYX2W.com.touringgroup.rooms.shared"
    static let service = "com.touringgroup.rooms.widget"
    static let account = "shared-links"
    struct Item: Codable { var url: String; var text: String; var title: String; var at: Double }

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrAccessGroup as String: group]
    }
    static func all() -> [Item] {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: d)) ?? []
    }
    static func add(_ it: Item) {
        let list = Array((all() + [it]).suffix(5))
        guard let d = try? JSONEncoder().encode(list) else { return }
        let attrs: [String: Any] = [kSecValueData as String: d,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(base as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            var add = base
            for (k, v) in attrs { add[k] = v }
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

@objc(ShareViewController)
class ShareViewController: UIViewController {
    private let card = UIView()
    private let head = UILabel()
    private let line = UILabel()
    private let done = UIButton(type: .system)
    private var closed = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)

        card.backgroundColor = UIColor(white: 0.11, alpha: 1)
        card.layer.cornerRadius = 22
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        head.text = "Print Run"
        head.font = .systemFont(ofSize: 22, weight: .heavy)
        head.textColor = .white
        line.text = "Getting it…"
        line.font = .systemFont(ofSize: 16)
        line.textColor = UIColor(white: 0.62, alpha: 1)
        line.numberOfLines = 0

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Done"
        cfg.baseBackgroundColor = .white
        cfg.baseForegroundColor = .black
        cfg.cornerStyle = .capsule
        done.configuration = cfg
        done.addTarget(self, action: #selector(close), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [head, line, done])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(20, after: line)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            done.heightAnchor.constraint(equalToConstant: 48)
        ])

        Task { await collect() }
    }

    private func collect() async {
        var url = "", text = "", title = ""
        for item in (extensionContext?.inputItems as? [NSExtensionItem]) ?? [] {
            if title.isEmpty, let t = item.attributedTitle?.string { title = t }
            if text.isEmpty, let t = item.attributedContentText?.string { text = t }
            for p in item.attachments ?? [] {
                if url.isEmpty, p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) as? URL {
                    url = u.absoluteString
                }
                if text.isEmpty, p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) as? String {
                    text = s
                }
            }
        }
        guard !(url.isEmpty && text.isEmpty && title.isEmpty) else {
            line.text = "There was nothing here Print Run could log."
            return
        }
        ShareQueue.add(.init(url: url, text: text, title: title, at: Date().timeIntervalSince1970 * 1000))
        let name = Self.guess(title: title, text: text)
        line.text = name.isEmpty
            ? "Saved. Open Print Run and it's ready to log."
            : "Saved \(name). Open Print Run and it's ready to log."
        await nudge(name)
        try? await Task.sleep(nanoseconds: 2_200_000_000)
        close()
    }

    /// a name to show: the shared title, or what's in quotes in "Watch 'Severance' on…"
    static func guess(title: String, text: String) -> String {
        if !title.isEmpty, !title.lowercased().hasPrefix("http") { return String(title.prefix(60)) }
        for (o, c) in [("“", "”"), ("‘", "’"), ("\"", "\""), (" '", "' "), (" '", "'")] {
            if let a = text.range(of: o), let b = text.range(of: c, range: a.upperBound..<text.endIndex) {
                let s = text[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { return String(s.prefix(60)) }
            }
        }
        return ""
    }

    /// a notification to tap, if Rooms is allowed them; it opens the app on the log
    private func nudge(_ name: String) async {
        let c = UNUserNotificationCenter.current()
        let s = await c.notificationSettings()
        guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
        let n = UNMutableNotificationContent()
        n.title = "Log it in Print Run"
        n.body = name.isEmpty ? "Tap to log what you shared." : "Tap to log \(name)."
        try? await c.add(UNNotificationRequest(identifier: "share-\(Int(Date().timeIntervalSince1970))", content: n, trigger: nil))
    }

    @objc private func close() {
        guard !closed else { return }
        closed = true
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
