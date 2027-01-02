import SwiftUI
import UIKit
import UniformTypeIdentifiers
import RoomsKit

/// Bring a log from Letterboxd, Goodreads, Steam, TV Time or Trakt (openImport in
/// index.html): choose the file or paste it, see what's in it, then each row is matched,
/// rated what you rated, and anything already logged is left alone.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var fileName = ""
    @State private var pasting = false
    @State private var choosing = false
    /// read, but the file doesn't say what they are
    @State private var unsure: ImportRead?
    @State private var shelve = true
    @State private var read: ImportRead?
    @State private var use: Kind?
    @State private var msg = ""
    @State private var running = false
    @State private var stopping = false
    @State private var done = 0
    @State private var now = ""
    @State private var result: ImportResult?
    /// the run in progress, stopped if the sheet closes
    @State private var job: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bring your log with you").font(K.title).foregroundStyle(K.text)
                }
                if let result { finished(result) } else if running || read != nil { preview } else { form }
            }
            .padding(.horizontal, K.gutter).padding(.top, 60).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { if !running { BackButton().padding(.leading, 14).padding(.top, 6) } }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.zip, .commaSeparatedText, .json, .plainText, .text]) { r in
            guard case .success(let url) = r else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: url) else { msg = "Couldn't open that file."; return }
            pasting = false
            readFile(d, name: url.lastPathComponent)
        }
        .task { await demo() }
        .onDisappear { job?.cancel(); UIApplication.shared.isIdleTimerDisabled = false }
        // a swipe down half way through would stop it, and the phone sleeping would too
        .interactiveDismissDisabled(running)
        .onChange(of: running) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
    }

    // MARK: choosing

    /// how to get it out of each, then one button for whatever that gave you (the owner's pick, B)
    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            from("Letterboxd", "On letterboxd.com: Settings, Data, Export your data.")
            Hairline().padding(.leading, 16)
            from("Goodreads", "On a computer: My Books, Import and export.")
            Hairline().padding(.leading, 16)
            from("Trakt", "On trakt.tv: Settings, Data, then export.")
        }
        .background(RoundedRectangle(cornerRadius: K.radius, style: .continuous).fill(K.card))
        VStack(alignment: .leading, spacing: 10) {
            Button("Choose the zip or file") { choosing = true }.buttonStyle(.pill)
            Button(pasting ? "Paste it below" : "Or paste it in") { withAnimation { pasting = true } }.buttonStyle(.quiet)
            if pasting {
                TextEditor(text: $text)
                    .font(.fit(size: 12, design: .monospaced)).foregroundStyle(K.text)
                    .scrollContentBackground(.hidden).frame(minHeight: 140).keynoteField()
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Date,Name,Year,Rating\n2024-03-02,Aftersun,2022,5").font(.fit(size: 12, design: .monospaced))
                                .foregroundStyle(K.tertiary).padding(16).allowsHitTesting(false)
                        }
                    }
                Button("Read it") { fileName = ""; take(Importer.read(text)) }.buttonStyle(.greyPill).disabled(text.isEmpty)
            }
        }
        if !msg.isEmpty { Text(msg).font(K.sub).foregroundStyle(K.orangeText).fixedSize(horizontal: false, vertical: true) }
        // only when the file doesn't say
        if let unsure {
            label("What are they?") {
                Wrap(spacing: 8) {
                    ForEach(Kind.allCases, id: \.self) { k in Chip(text: k.plural, on: false) { show(unsure, as: k) } }
                }
            }
        }
        Text("Your watchlist goes to Up next. Anything you've already logged is left alone. Steam, a saved TV Time file, or any spreadsheet with a title column works too.")
            .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func from(_ app: String, _ how: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(app).font(K.row).foregroundStyle(K.text)
            Text(how).font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }

    // MARK: what's in it, and going

    @ViewBuilder private var preview: some View {
        if let read, let use {
            let items = read.items
            let kinds = Kind.allCases.filter { k in items.contains { ($0.kind ?? use) == k } }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("\(items.count) rows · \(kinds.map(\.label).joined(separator: " and "))").font(K.row).foregroundStyle(K.text)
                    Spacer()
                    Text(fileName.isEmpty ? "preview" : fileName).font(K.caption).foregroundStyle(K.tertiary).lineLimit(1)
                }
                .padding(.bottom, 8)
                ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { pair in
                    row(pair.element)
                }
                if items.count > 5 {
                    Text("and \(items.count - 5) more").font(K.sub).foregroundStyle(K.secondary).padding(.top, 8)
                }
            }
            .card(padding: 16)
            if !running, done == 0, items.contains(where: { $0.score == nil && !$0.watched }) {
                label("Anything without a rating") {
                    Wrap(spacing: 8) {
                        Chip(text: "Put it in Up next", on: shelve) { shelve = true }
                        Chip(text: "Leave it out", on: !shelve) { shelve = false }
                    }
                }
            }
            // the bar only once it's going: an empty one before you tap Import reads as stuck
            if running || done > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    Meter(fraction: items.isEmpty ? 0 : Double(done) / Double(items.count), height: 6)
                    Text(running ? "\(done) of \(items.count) · \(now)" : " ").font(K.sub).monospacedDigit().foregroundStyle(K.secondary).lineLimit(1)
                    if running { Text("Keep Print Run open until it's done.").font(K.sub).foregroundStyle(K.tertiary) }
                }
            }
            HStack(spacing: 10) {
                Button(running ? "Importing" : "Import \(items.count)") { go(items, kind: use) }
                    .buttonStyle(.pill).disabled(running)
                if running { Button("Stop") { stopping = true; job?.cancel() }.buttonStyle(.quiet).disabled(stopping) }
                if !running { Button("Back") { self.read = nil }.buttonStyle(.quiet) }
            }
        }
    }

    private func row(_ x: ImportItem) -> some View {
        var bits: [String] = []
        if !x.year.isEmpty { bits.append(x.year) }
        if let r = x.rating { bits.append(Score.label(max(1, min(10, Int((r * 2).rounded()))))) }
        if let d = Stamp.date(x.date) { bits.append(d.formatted(.dateTime.day().month(.abbreviated).year())) }
        return VStack(alignment: .leading, spacing: 2) {
            Text(x.title).font(K.body).foregroundStyle(K.text).lineLimit(1)
            if !bits.isEmpty { Text(bits.joined(separator: " · ")).font(K.sub).foregroundStyle(K.secondary) }
        }
        .padding(.vertical, 6)
    }

    private func finished(_ r: ImportResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Imported \(r.added)").font(K.section).foregroundStyle(K.text)
                Spacer()
                if !r.missed.isEmpty { Text("\(r.missed.count) skipped").font(K.caption).foregroundStyle(K.tertiary) }
            }
            if r.had > 0 {
                Text("\(r.had) you'd already logged, left alone.").font(K.sub).foregroundStyle(K.secondary)
            }
            if r.leftOut > 0 {
                Text("\(r.leftOut) without a rating \(r.leftOut == 1 ? "was" : "were") left out. Print Run needs a score to log something.")
                    .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if r.failed > 0 {
                Text("\(r.failed) didn't go in: the connection dropped. Run the same file again and only those come in.")
                    .font(K.sub).foregroundStyle(K.orangeText).fixedSize(horizontal: false, vertical: true)
            }
            if r.missed.isEmpty && r.failed == 0 {
                Text("All matched. Your taste just got a lot sharper.").font(K.sub).foregroundStyle(K.secondary)
            } else if !r.missed.isEmpty {
                let more = r.missed.count > 8 ? " and \(r.missed.count - 8) more" : ""
                Text("Couldn't match: \(r.missed.prefix(8).joined(separator: ", "))\(more). Search for those by hand.")
                    .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
            }
            BackLink()
        }
        .card(padding: 16)
    }

    private func label<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(K.caption).foregroundStyle(K.secondary)
            c()
        }
    }

    // MARK: doing it

    /// a zip as the app gave it, or one file out of it
    private func readFile(_ d: Data, name: String) {
        fileName = name
        if Zip.isZip(d) {
            let files = Zip.files(d) { $0.lowercased().hasSuffix(".csv") || $0.lowercased().hasSuffix(".json") }
            take(Importer.read(files: files.map { (name: $0.name, text: Self.words($0.data)) }))
        } else {
            take(Importer.read(Self.words(d), file: name))
        }
    }

    private static func words(_ d: Data) -> String { String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? "" }

    private func take(_ r: ImportRead) {
        unsure = nil
        guard !r.items.isEmpty else {
            msg = "We couldn't find a log in \(fileName.isEmpty ? "that" : fileName). It needs a column of titles."
            return
        }
        guard let k = r.kind ?? (r.items.allSatisfy { $0.kind != nil } ? r.items[0].kind : nil) else { msg = ""; unsure = r; return }
        show(r, as: k)
    }

    private func show(_ r: ImportRead, as k: Kind) {
        msg = ""; unsure = nil; use = k; done = 0
        withAnimation { read = r }
    }

    private func go(_ items: [ImportItem], kind: Kind) {
        guard !running else { return }
        running = true
        job = Task {
            var out = ImportResult()
            var taken = Set<String>()
            for x in items {
                if Task.isCancelled { break }
                now = x.title
                let (o, id) = await model.importOne(x, kind: kind, shelve: shelve, skip: taken)
                if let id { taken.insert(id) }
                switch o {
                case .added: out.added += 1
                case .had: out.had += 1
                case .leftOut: out.leftOut += 1
                case .missed: out.missed.append(x.title)
                case .failed: out.failed += 1
                }
                done += 1
                // be kind to the catalog
                if !model.service.isDemo { try? await Task.sleep(for: .milliseconds(120)) }
            }
            // on its own: Stop cancels this job, and what did come in still has to show
            await Task { await model.load() }.value
            running = false
            job = nil
            stopping = false
            Haptics.done()
            withAnimation { result = out }
        }
    }

    /// CI's shots: a Letterboxd file read, and the same file brought in
    private func demo() async {
        guard let s = model.launch.screen, s == .importing || s == .imported else { return }
        text = "Date,Name,Year,Letterboxd URI,Rating\n2024-01-06,Thief,1981,https://boxd.it/1,4\n2024-02-11,Collateral,2004,https://boxd.it/2,4.5\n"
            + "2024-03-02,Heat,1995,https://boxd.it/3,5\n2024-03-30,Manhunter,1986,https://boxd.it/4,\n2024-04-20,Blackhat,2015,https://boxd.it/5,2.5\n"
            + "2024-05-02,Ali,2001,https://boxd.it/6,3.5\n"
        fileName = "ratings.csv"
        take(Importer.read(text, file: fileName))
        if s == .imported, let use, let read {
            try? await Task.sleep(for: .seconds(0.4))
            go(read.items, kind: use)
        }
    }
}

struct ImportResult: Equatable {
    var added = 0
    var had = 0
    var leftOut = 0
    var missed: [String] = []
    /// lost to the connection, not to matching
    var failed = 0
}

/// "Done": out of the sheet, or back to settings
private struct BackLink: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button("Done") { dismiss() }.buttonStyle(.greyPill).padding(.top, 4)
    }
}

enum ImportOutcome { case added, had, leftOut, missed, failed }

extension AppModel {
    /// one row in (runImport): matched, then logged with its own day, put on Up next, or
    /// picked up as something you're watching. Gives back the title it matched.
    func importOne(_ x: ImportItem, kind: Kind, shelve: Bool, skip: Set<String>) async -> (ImportOutcome, String?) {
        guard let me else { return (.missed, nil) }
        let plan = Importer.plan(x, shelve: shelve)
        if plan == .leftOut { return (.leftOut, nil) }
        let k = x.kind ?? kind
        let hit: Work?
        if let id = x.id {
            hit = Work(id: id, kind: k, title: x.title, year: x.year.isEmpty ? nil : x.year)
        } else {
            hit = Importer.match(await catalog.search(x.title, kinds: [k]).hits, for: x, kind: k)
        }
        guard let hit else { return (outbox.online ? .missed : .failed, nil) }
        if skip.contains(hit.id) || snapshot?.logged(hit.id) == true { return (.had, hit.id) }
        do {
            let w = try await service.ensureWork(hit, parents: [])
            switch plan {
            case .log(let score):
                var ctx: [String: JSONValue] = ["imported": .bool(true)]
                if x.day == nil { ctx["before"] = .bool(true) }
                // years of old logs at once stay with your rooms: only what you log here starts with everyone
                let d = EntryDraft(workId: w.id, ratedOn: x.day ?? Stamp.today(), score: score, context: ctx)
                _ = try await service.save(d, userId: me.id, editId: nil)
            case .watching:
                if snapshot?.myNow(w.id) == nil { try await service.startNow(w.id, at: nil, userId: me.id, started: false) }
            case .upNext:
                if snapshot?.inUpNext(w.id) != true {
                    let list = try await service.setUpNext(w.id, on: true, userId: me.id, listId: snapshot?.upNextListId)
                    snapshot?.upNextListId = list
                }
            case .leftOut: break
            }
            return (.added, w.id)
        } catch {
            return (RoomsError.refused(error) ? .missed : .failed, nil)
        }
    }
}
