import Foundation
import AppIntents
import CoreSpotlight
import UniformTypeIdentifiers
import RoomsKit

// Your titles in the iPhone's own search, and "Log Heat in Print Run" to Siri. Both work from a
// list kept on the phone (Findable), written again when your log changes and cleared on sign-out.

@MainActor enum PhoneSearch {
    private nonisolated static let nextKey = "siriTitles"
    private static var writing: Task<Void, Never>?
    private static var last: [Findable]?

    /// what Siri can be asked for by name
    nonisolated static var next: [Findable] {
        UserDefaults.standard.data(forKey: nextKey).flatMap { try? JSONDecoder().decode([Findable].self, from: $0) } ?? []
    }

    static func update(_ s: Snapshot) {
        let next = Findable.next(s)
        if next != Self.next {
            UserDefaults.standard.set(try? JSONEncoder().encode(next), forKey: nextKey)
            PrintRunShortcuts.updateAppShortcutParameters()
        }
        let all = Findable.all(s)
        if all != last { last = all; write(all) }
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: nextKey)
        PrintRunShortcuts.updateAppShortcutParameters()
        last = nil
        write([])
    }

    /// one at a time, in order, so signing out can't be overtaken by the write before it
    private static func write(_ all: [Findable]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let before = writing
        writing = Task.detached(priority: .utility) {
            await before?.value
            let items = all.map { f in
                let a = CSSearchableItemAttributeSet(contentType: .content)
                a.title = f.title
                a.contentDescription = f.line
                return CSSearchableItem(uniqueIdentifier: f.id, domainIdentifier: "titles", attributeSet: a)
            }
            let index = CSSearchableIndex.default()
            try? await index.deleteSearchableItems(withDomainIdentifiers: ["titles"])
            if !items.isEmpty { try? await index.indexSearchableItems(items) }
        }
    }
}

// MARK: Siri

struct TitleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Title"
    static let defaultQuery = TitleQuery()
    /// the whole of it (Findable.token), so it can be opened without looking it up
    var id: String
    var title: String
    var line: String
    init(_ f: Findable) { id = f.token; title = f.title; line = f.line }
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(line)") }
}

struct TitleQuery: EntityStringQuery {
    func entities(for identifiers: [TitleEntity.ID]) async throws -> [TitleEntity] {
        identifiers.compactMap { Findable(token: $0).map(TitleEntity.init) }
    }
    /// what you're on and Up next first, then the same search the app does
    func entities(matching string: String) async throws -> [TitleEntity] {
        let mine = PhoneSearch.next.filter { $0.title.localizedCaseInsensitiveContains(string) }
        let had = Set(mine.map(\.id))
        let found = await WorkerCatalog().search(string, kinds: Kind.allCases).hits.map { Findable($0) }.filter { !had.contains($0.id) }
        return (mine + found).prefix(12).map(TitleEntity.init)
    }
    func suggestedEntities() async throws -> [TitleEntity] { PhoneSearch.next.map(TitleEntity.init) }
}

/// opens the log sheet on a title. The stars are still yours to give: nothing's logged until you do
struct LogTitleIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a title"
    static let description = IntentDescription("Opens Print Run ready for your stars.")
    static let openAppWhenRun = true

    @Parameter(title: "Title", requestValueDialog: "What did you finish?") var what: TitleEntity

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$what)") }

    @MainActor func perform() async throws -> some IntentResult {
        if let f = Findable(token: what.id) { SpokenLog.arrive(f) }
        return .result()
    }
}

struct PrintRunShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogTitleIntent(),
                    phrases: ["Log \(\.$what) in \(.applicationName)",
                              "Log \(\.$what) on \(.applicationName)",
                              "Log something in \(.applicationName)"],
                    shortTitle: "Log a title", systemImageName: "star")
    }
}

/// carries what Siri was asked to log to the model, as QuickAction does for the app icon
@MainActor enum SpokenLog {
    nonisolated static let came = Notification.Name("spokenLog")
    static var pending: Findable?
    static func arrive(_ f: Findable) {
        pending = f
        NotificationCenter.default.post(name: came, object: nil)
    }
}

extension AppModel {
    func takeSpoken() async {
        guard phase == .ready, let f = SpokenLog.pending else { return }
        SpokenLog.pending = nil
        logging = nil
        front = nil
        var w = work(f.id)
        if w == nil {
            let got = await catalog.detail(Work(id: f.id, kind: Kind(id: f.id), title: f.title))
            w = got.title.isEmpty ? nil : got
        }
        if let w { openLog(LogTarget(work: w)) }
    }
}
