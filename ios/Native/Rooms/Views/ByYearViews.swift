import SwiftUI
import RoomsKit

struct YearRef: Hashable { var kind: Kind; var year: Int }

/// Best by year (the owner's pick, A): your best of each year things came out, one cover a
/// year. The Journal is about when you logged it; this isn't. What counts is in RoomsKit's ByYear.
struct ByYearShelf: View {
    @Environment(AppModel.self) private var model
    var snap: Snapshot
    /// inside a sheet's own stack a year pushes; from a tab it opens the sheet
    var pushes = false
    @AppStorage("byYearKind") private var kind = Kind.film
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

    var body: some View {
        let years = ByYear.shelf(snap, kind: kind)
        VStack(alignment: .leading, spacing: 16) {
            ChipRow {
                ForEach(Kind.allCases, id: \.self) { k in
                    Chip(text: k.plural, on: kind == k, symbol: Symbols.kind(k)) { kind = k; Haptics.tap() }
                }
            }
            if years.isEmpty {
                ShelfEmpty(title: "No \(kind.plural.lowercased()) yet", text: "Log one and it stands under the year it came out.",
                           symbol: Symbols.kind(kind), action: "Log \(RankedShelf.one(kind))") { model.open(.search) }
            } else {
                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(years) { y in
                        let ref = YearRef(kind: kind, year: y.year)
                        Group {
                            if pushes { NavigationLink(value: ref) { tile(y) } }
                            else { Button { model.open(.year(ref)) } label: { tile(y) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(spoken(y))
                    }
                }
                .padding(.horizontal, K.gutter)
            }
        }
    }

    private func tile(_ y: ByYear.Year) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(y.year)).font(.fit(size: 18, weight: .bold)).monospacedDigit()
                .foregroundStyle(y.ids.isEmpty ? K.secondary : K.text)
            if let top = y.ids.first {
                FlexPoster(work: model.work(top) ?? snap.work(top))
                HStack(spacing: 5) {
                    if let sc = Rank.scoreOf(snap, top) { ScoreText(score: Int(sc.rounded()), size: 13) }
                    if y.ids.count > 1 { Text("1 of \(y.ids.count)").font(.fit(size: 13)).foregroundStyle(K.secondary) }
                }
                .lineLimit(1)
            } else {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.fit(size: 18, weight: .bold)).foregroundStyle(K.orange)
                            Text("Find one").font(.fit(size: 13)).foregroundStyle(K.secondary)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: K.posterRadius, style: .continuous)
                        .strokeBorder(K.tertiary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            }
        }
        .contentShape(Rectangle())
    }

    private func spoken(_ y: ByYear.Year) -> String {
        guard let top = y.ids.first else { return "\(y.year), nothing logged. Find one" }
        var bits = [String(y.year), model.work(top)?.title ?? ""]
        if let sc = Rank.scoreOf(snap, top) { bits.append("\(Score.stars(Int(sc.rounded()))) stars") }
        if y.ids.count > 1 { bits.append("best of \(y.ids.count)") }
        return bits.joined(separator: ", ")
    }
}

/// the shelf as a page of its own
struct ByYearPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Best by year").font(.fit(size: 36, weight: .heavy)).foregroundStyle(K.text)
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, K.gutter).padding(.top, 54)
                Text("Your best, by when it came out").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter)
                if let s = model.snapshot { ByYearShelf(snap: s, pushes: true).padding(.top, 14) }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
    }
}

/// One year: what you've logged from it, best first, then the well-rated ones you haven't,
/// each a tap from Up next.
struct YearPage: View {
    @Environment(AppModel.self) private var model
    var ref: YearRef
    @State private var found: [Work]?
    @State private var failed = false
    @State private var tries = 0
    @State private var picture: ShareWhat?

    var body: some View {
        let word = ref.kind.plural.lowercased()
        let came = ref.kind == .tv ? "started" : "came out"
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CutNumber(text: String(ref.year), height: 92, colour: K.orange).padding(.top, 60)
                if let s = model.snapshot {
                    let ids = ByYear.best(s, kind: ref.kind, year: ref.year)
                    Text(ids.isEmpty ? "No \(word) logged that \(came) in \(String(ref.year)) yet" : "Your best \(word) that \(came) in \(String(ref.year))")
                        .font(K.sub).foregroundStyle(K.secondary).padding(.top, 14).padding(.bottom, 8)
                    ForEach(Array(ids.enumerated()), id: \.element) { i, id in mine(i + 1, id, s) }
                    if !ByYear.best(s, kind: ref.kind, year: ref.year, shared: true).isEmpty {
                        Button { Haptics.tap(); picture = .best(ref) } label: { Label("Share this year", systemImage: "square.and.arrow.up") }
                            .buttonStyle(GreyPillButtonStyle(wide: false)).padding(.top, 14)
                    }
                    if ByYear.canFind(ref.kind) { others(s) }
                }
            }
            .padding(.horizontal, K.gutter).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .sharePicture($picture)
        .task(id: tries) {
            guard ByYear.canFind(ref.kind), found == nil else { return }
            failed = false
            let got = await model.catalog.best(of: ref.year, kind: ref.kind)
            guard !Task.isCancelled else { return }
            if let got { found = got } else { failed = true }
        }
        .task {
            guard model.launch.screen == .byyearshare else { return }
            try? await Task.sleep(for: .seconds(1))
            picture = .best(ref)
        }
    }

    private func mine(_ n: Int, _ id: String, _ s: Snapshot) -> some View {
        let w = model.work(id) ?? s.work(id)
        return Group {
            if let w {
                NavigationLink(value: w) {
                    HStack(spacing: 14) {
                        Text("\(n)").font(.fit(size: 20, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(n == 1 ? K.orange : K.secondary).frame(width: 24 * K.textScale, alignment: .leading)
                        words(w, s.myEntry(id).flatMap(Library.dnfWord))
                        if let sc = Rank.scoreOf(s, id) { ScoreText(score: Int(sc.rounded()), size: 15, colour: K.secondary) }
                    }
                    .padding(.vertical, 7).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func others(_ s: Snapshot) -> some View {
        let rest = found.map { ByYear.missing($0, s, year: ref.year) }
        // nothing to say when there's nothing left to find
        if failed || rest?.isEmpty != true {
            VStack(alignment: .leading, spacing: 2) {
                Text("Not logged yet").font(K.section).foregroundStyle(K.text)
                Text("Well rated, from \(String(ref.year))").font(K.sub).foregroundStyle(K.secondary)
            }
            .padding(.top, 30).padding(.bottom, 6)
        }
        if failed {
            Text("Couldn't load these. Check your connection and try again.").font(K.body).foregroundStyle(K.secondary)
            Button("Try again") { tries += 1 }.buttonStyle(GreyPillButtonStyle(wide: false)).padding(.top, 12)
        } else if let rest {
            ForEach(rest) { w in
                let queued = s.inUpNext(w.id)
                HStack(spacing: 14) {
                    NavigationLink(value: w) { HStack(spacing: 14) { words(w, nil) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                    Button { Task { await model.setUpNext(w, on: !queued) } } label: {
                        Image(systemName: queued ? "bookmark.fill" : "plus")
                            .font(.fit(size: 14, weight: .heavy)).foregroundStyle(queued ? K.onOrange : .black)
                            .frame(width: 32, height: 32).background(Circle().fill(queued ? K.orange : .white))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(queued ? "\(w.title) is in Up next" : "Add \(w.title) to Up next")
                }
                .padding(.vertical, 7)
            }
        } else {
            HeadsLoading().frame(maxWidth: .infinity).padding(.top, 20)
        }
    }

    @ViewBuilder private func words(_ w: Work, _ dnf: String?) -> some View {
        Poster(work: w, width: 46, radius: 5)
        VStack(alignment: .leading, spacing: 2) {
            Text(w.title).font(K.row).foregroundStyle(K.text).lineLimit(2)
            if let sub = dnf ?? w.creator { Text(sub).font(K.sub).foregroundStyle(K.secondary).lineLimit(1) }
        }
        Spacer(minLength: 8)
    }
}

/// your best that came out in a year, as a picture: five at most, never what you kept to yourself
struct BestYearCard: View {
    var ref: YearRef
    var snap: Snapshot

    var body: some View {
        let ids = Array(ByYear.best(snap, kind: ref.kind, year: ref.year, shared: true).prefix(5))
        VStack(alignment: .leading, spacing: 0) {
            Text("\(snap.me.handle)'s best \(ref.kind.plural.lowercased()) of").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
            CutNumber(text: String(ref.year), height: 84, colour: K.orange, rolls: false).padding(.top, 10)
            // one or two stand big; more is a list
            if ids.count <= 2 {
                Spacer(minLength: 0)
                HStack(alignment: .top, spacing: 14) {
                    ForEach(ids, id: \.self) { id in
                        VStack(alignment: .leading, spacing: 8) {
                            Poster(work: snap.work(id), width: ids.count == 1 ? 220 : 147, radius: 8)
                            Text(snap.work(id)?.title ?? "").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                            stars(id)
                        }
                        .frame(width: ids.count == 1 ? 220 : 147, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.system(size: 18, weight: .heavy)).foregroundStyle(i == 0 ? K.orange : .white.opacity(0.6)).frame(width: 18)
                            Poster(work: snap.work(id), width: 40, radius: 5)
                            Text(snap.work(id)?.title ?? "").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                .lineLimit(2).minimumScaleFactor(0.85)
                            Spacer(minLength: 4)
                            stars(id)
                        }
                        .padding(.vertical, 8)
                    }
                }
                .padding(.top, 18)
            }
            Spacer(minLength: 0)
            CardFoot().frame(maxWidth: .infinity).padding(.bottom, 26)
        }
        .padding(.horizontal, 26).padding(.top, 40)
        .frame(width: 360, height: 640, alignment: .leading)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func stars(_ id: String) -> some View {
        if let sc = Rank.scoreOf(snap, id) {
            Text(Score.label(Int(sc.rounded()))).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).fixedSize()
        }
    }
}
