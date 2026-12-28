import SwiftUI
import RoomsKit

/// One search over films and shows (TMDB), books (Open Library) and games (IGDB): what you
/// already know first, then the sources, then "Directed by …" when a name was typed
/// (doSearch and paintHits in index.html).
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("searchKinds") private var kindsRaw = "film,tv,book,game"
    /// what you looked for lately, newest first, one per line
    @AppStorage("recentSearches") private var recentRaw = ""
    @State private var term = ""
    @State private var result = SearchResult()
    @State private var searching = false
    @State private var searched = ""
    /// handles like what was typed (find_people)
    @State private var people: [Profile] = []
    @FocusState private var focused: Bool
    @State private var forPeople = false
    @State private var tries = 0
    /// fewer than three logs when it opened, so it leads with covers to rate. Held while it's
    /// open: the third log doesn't take them out from under your thumb
    @State private var isNew = false

    private var kinds: [Kind] { kindsRaw.split(separator: ",").compactMap { Kind(rawValue: String($0)) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(K.secondary)
                    TextField("", text: $term, prompt: Text(forPeople ? "Someone's handle" : "Films, shows, books, games").foregroundStyle(K.tertiary))
                        .font(K.body).foregroundStyle(K.text).tint(K.orange)
                        .focused($focused).submitLabel(.search).autocorrectionDisabled()
                    if !term.isEmpty {
                        Button { term = ""; focused = true } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(K.tertiary).frame(width: 40, height: 44).contentShape(Rectangle())
                        }
                        .padding(.trailing, -12)
                        .accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
                Button("Cancel") { dismiss() }.buttonStyle(.quiet)
            }
            .padding(.horizontal, K.gutter).padding(.top, 18)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Kind.allCases, id: \.self) { k in
                        Chip(text: k.plural, on: kinds.contains(k), symbol: Symbols.kind(k)) { toggle(k) }
                    }
                }
                .padding(.horizontal, K.gutter)
            }
            .scrollIndicators(.hidden)
            .padding(.vertical, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !people.isEmpty {
                        Group_(title: "People") { ForEach(people.prefix(3)) { PersonHitRow(person: $0) } }
                    }
                    let local = known
                    if !local.isEmpty {
                        Group_(title: "Yours") { ForEach(local) { HitRow(work: $0) } }
                    }
                    let fresh = result.hits.filter { h in !local.contains { $0.id == h.id } }
                    if !fresh.isEmpty {
                        Group_(title: local.isEmpty ? nil : "Everything else") {
                            ForEach(Array(fresh.enumerated()), id: \.element.id) { i, w in HitRow(work: w).dealIn(i) }
                        }
                    }
                    if let p = result.person {
                        let theirs = p.hits.filter { h in !local.contains { $0.id == h.id } }
                        if !theirs.isEmpty { Group_(title: p.label) { ForEach(theirs) { HitRow(work: $0) } } }
                    }
                    // some came back and some didn't: say which, rather than let it look like there's nothing
                    if !searching && !result.failed.isEmpty && !(local.isEmpty && result.hits.isEmpty) {
                        Text("Couldn't reach \(failedNames).").font(K.sub).foregroundStyle(K.secondary).padding(.horizontal, K.gutter).padding(.top, 16)
                        Button("Try again") { tries += 1 }.buttonStyle(.quiet).padding(.horizontal, K.gutter).padding(.top, 4)
                    }
                    if searching && result.hits.isEmpty {
                        LookingFace().frame(maxWidth: .infinity).padding(.top, 50)
                    } else if !searched.isEmpty && local.isEmpty && result.hits.isEmpty && result.person == nil && people.isEmpty {
                        VStack(spacing: 12) {
                            EmptyFace()
                            Text(result.failed.isEmpty ? "Nothing called that\(narrowed ? " in \(Feed.list(kinds.map { $0.plural.lowercased() }, max: 4))" : "")." : "Couldn't reach \(failedNames).")
                                .font(K.body).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                            if !result.failed.isEmpty { Button("Try again") { tries += 1 }.buttonStyle(GreyPillButtonStyle(wide: false)) }
                            else if narrowed {
                                Button("Look in everything") { kindsRaw = Kind.allCases.map(\.rawValue).joined(separator: ",") }.buttonStyle(GreyPillButtonStyle(wide: false))
                            }
                        }
                        .frame(maxWidth: .infinity).padding(K.gutter).padding(.top, 20)
                    } else if term.trimmingCharacters(in: .whitespaces).count < 2 {
                        if forPeople {
                            Text("Type a title, who made it, or someone's handle.").font(K.body).foregroundStyle(K.secondary).padding(K.gutter)
                        } else {
                            if isNew { SeenAny(kinds: kinds) { focused = true } }
                            SearchIdeasView(recent: recent, pick: { term = $0 }, forget: { recentRaw = "" })
                        }
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: term + "|" + kindsRaw + "|\(tries)") { await search() }
        .onAppear {
            if model.peopleSearch { forPeople = true; model.peopleSearch = false }
            if let words = model.searchPrefill { term = words; model.searchPrefill = nil }
            else if model.launch.screen == .search, term.isEmpty { term = "mann" }
            else if model.launch.screen == .searchideas { recentRaw = "le guin\nseverance\nheat" }
            else if model.launch.screen == .seenany { recentRaw = ""; isNew = true }
            else if !forPeople, let s = model.snapshot, SearchIdeas.isNew(s) { isNew = true }
            else { focused = true }
        }
        .onDisappear {
            // only a search that found something is worth offering again
            if !searched.isEmpty, !result.hits.isEmpty || !known.isEmpty {
                recentRaw = SearchIdeas.remember(searched, in: recent).joined(separator: "\n")
            }
        }
    }

    private var narrowed: Bool { kinds.count < Kind.allCases.count }
    private var failedNames: String { result.failed.map { $0.plural.lowercased() }.joined(separator: " or ") }
    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }

    /// what you've logged, have on Up next or are on now, that matches
    private var known: [Work] {
        let t = term.trimmingCharacters(in: .whitespaces).lowercased()
        guard t.count >= 2, let s = model.snapshot else { return [] }
        let mineIds = Set(s.mine.map(\.workId) + s.upNext.map(\.workId) + s.nows.filter { $0.userId == s.me.id }.map(\.workId))
        return s.works.values.filter { w in
            mineIds.contains(w.id) && kinds.contains(w.kind) && !w.isPart
                && (w.title.lowercased().contains(t) || (w.creator ?? "").lowercased().contains(t))
        }
        .sorted { (s.myEntry($0.id)?.score ?? 0, $0.title) > (s.myEntry($1.id)?.score ?? 0, $1.title) }
    }

    private func toggle(_ k: Kind) {
        Haptics.tap()
        var on = kinds
        if on.contains(k) { if on.count > 1 { on.removeAll { $0 == k } } } else { on.append(k) }
        kindsRaw = Kind.allCases.filter(on.contains).map(\.rawValue).joined(separator: ",")
    }

    private func search() async {
        let t = term.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { result = SearchResult(); searched = ""; people = []; searching = false; return }
        try? await Task.sleep(for: .milliseconds(320))
        guard !Task.isCancelled else { return }
        searching = true
        // a newer search takes over; this one never leaves the spinner going
        defer { if !Task.isCancelled { searching = false } }
        async let ps = try? model.service.findPeople(t)
        let r = await model.catalog.search(t, kinds: kinds)
        let found = await ps ?? []
        guard !Task.isCancelled else { return }
        result = r; searched = t; searching = false
        people = found.filter { $0.id != model.me?.id }
    }
}

/// a titled run of rows
private struct Group_<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title).font(K.caption).textCase(.uppercase).tracking(0.5).foregroundStyle(K.secondary)
                    .padding(.horizontal, K.gutter).padding(.top, 18).padding(.bottom, 6)
            }
            content
        }
    }
}

/// a search hit: tap for its page; the star logs it, + puts it on Up next; your score if you've logged it
struct HitRow: View {
    @Environment(AppModel.self) private var model
    var work: Work

    var body: some View {
        let snap = model.snapshot
        let mine = snap?.myEntry(work.id)
        let queued = snap?.inUpNext(work.id) == true
        NavigationLink(value: work) {
            HStack(spacing: 14) {
                Poster(work: work, width: 46, radius: 6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(work.title).font(K.row).foregroundStyle(K.text).lineLimit(2).multilineTextAlignment(.leading)
                    Text(subline(work)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let mine {
                    ScoreText(score: mine.score, size: 15, colour: K.secondary)
                } else {
                    // seen it already: straight to the stars, without its page
                    if (work.release ?? "") <= Stamp.today() {
                        Button { Haptics.tap(); model.logging = LogTarget(work: work, edit: nil) } label: {
                            Image(systemName: "star.fill")
                                .font(.fit(size: 13, weight: .bold)).foregroundStyle(K.text)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(K.raised))
                                .frame(width: 40, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, -6)
                        .accessibilityLabel("\(work.kind.verb) it")
                    }
                    Button {
                        Task { await model.setUpNext(work, on: !queued) }
                    } label: {
                        Image(systemName: queued ? "bookmark.fill" : "plus")
                            .font(.fit(size: 14, weight: .bold)).foregroundStyle(queued ? K.text : .black)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(queued ? K.raised : .white))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(queued ? "In Up next" : "Add to Up next")
                }
            }
            .padding(.horizontal, K.gutter).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { model.logging = LogTarget(work: work, edit: nil) } label: { Label("\(work.kind.verb) it", systemImage: "star") }
            if mine == nil {
                Button { Task { await model.setUpNext(work, on: !queued) } } label: {
                    Label(queued ? "Take out of Up next" : "Add to Up next", systemImage: queued ? "bookmark.slash" : "bookmark")
                }
            }
        }
    }
}

/// "Film · 1995 · Michael Mann"
func subline(_ w: Work) -> String {
    [w.kind.label, w.year, w.creator].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
}

/// a small rounded choice, on or off
struct Chip: View {
    var text: String
    var on: Bool
    /// orange when off (a person, among the log sheet's reasons)
    var tint = false
    /// a small orange dot before it: one of your usual reasons
    var dot = false
    /// a cut-out symbol before the words (a log reason's)
    var symbol: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Cut(name: symbol, size: 17) }
                (dot ? Text("• ").foregroundColor(K.orange) + Text(text) : Text(text))
            }
            .font(.fit(size: 14, weight: .semibold))
                .foregroundStyle(on ? .black : tint ? K.orange : K.text)
                .padding(.leading, symbol == nil ? 14 : 11).padding(.trailing, 14).frame(height: 34)
                .background(Capsule().fill(on ? .white : tint ? K.orange.opacity(0.16) : K.card))
                .modifier(Land(on: on, frames: Moves.chipPop, duration: 0.32))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// somebody whose handle is like what was typed: their page, and Follow
struct PersonHitRow: View {
    @Environment(AppModel.self) private var model
    var person: Profile

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: PersonRef(id: person.id)) {
                HStack(spacing: 12) {
                    CharacterView(person, size: FaceSize.row)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.handle).font(K.row).foregroundStyle(K.text)
                        if let sub { Text(sub).font(K.sub).foregroundStyle(K.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            let on = model.following(person.id)
            Button(on ? "Following" : "Follow") { Task { await model.setFollow(person.id, on: !on) } }
                .font(.fit(size: 14, weight: .semibold)).foregroundStyle(on ? K.text : .black)
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(on ? K.raised : .white))
                .buttonStyle(.plain)
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 8)
    }

    /// the room you share, else what they say about themselves
    private var sub: String? {
        guard let s = model.snapshot else { return person.bio }
        let shared = s.rooms.first { r in s.roomMembers.contains { $0.roomId == r.id && $0.userId == person.id } }
        if let shared { return "In \(shared.name)" }
        return person.bio.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// For someone new: covers of things nearly everyone's seen, a tap to rate each (the owner's
/// pick, 3B). The keyboard waits until you tap the box.
private struct SeenAny: View {
    @Environment(AppModel.self) private var model
    var kinds: [Kind]
    /// nothing to show, so the keyboard comes up after all
    var none: () -> Void
    @State private var looked = false
    /// what you'd logged already when it opened: no use asking about those
    @State private var had: Set<String> = []

    var body: some View {
        let list = SearchIdeas.famous(model.famous.filter { !had.contains($0.id) }, kinds: kinds)
        VStack(alignment: .leading, spacing: 0) {
            if !list.isEmpty {
                // (CI's shot of it is the demo's, who's logged plenty)
                let done = model.launch.screen != .seenany && model.snapshot.map { !SearchIdeas.isNew($0) } ?? false
                Text("Seen any of these?").font(.fit(size: 22, weight: .bold)).foregroundStyle(K.text)
                Text(done ? "That's three. Rate as many as you like." : "Tap one to rate it. Three gets you started.")
                    .font(K.sub).foregroundStyle(K.secondary).padding(.top, 3).padding(.bottom, 14)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(list) { w in
                        let mine = model.snapshot?.myEntry(w.id)
                        Button {
                            Haptics.tap()
                            if let mine { model.logging = LogTarget(work: w, edit: mine) } else { model.logging = LogTarget(work: w) }
                        } label: {
                            FlexPoster(work: w)
                                .overlay {
                                    if let mine {
                                        RoundedRectangle(cornerRadius: K.posterRadius, style: .continuous).fill(.black.opacity(0.6))
                                        ScoreText(score: mine.score, size: 22, colour: .white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(w.title)
                        .accessibilityIdentifier("seen:\(w.id)")
                    }
                }
            } else if !looked {
                HeadsLoading().frame(maxWidth: .infinity).padding(.vertical, 60)
            }
        }
        .padding(.horizontal, K.gutter).padding(.top, 8)
        .onAppear { if !looked { had = Set(model.snapshot?.mine.map(\.workId) ?? []) } }
        .task {
            await model.loadFamous()
            looked = true
            if model.famous.isEmpty { none() }
        }
    }
}

/// Before you type: what you looked for lately, and what your people logged this week.
private struct SearchIdeasView: View {
    @Environment(AppModel.self) private var model
    var recent: [String]
    var pick: (String) -> Void
    var forget: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !recent.isEmpty {
                HStack {
                    Text("Recent").font(K.caption).textCase(.uppercase).tracking(0.5).foregroundStyle(K.secondary)
                    Spacer()
                    Button("Clear", action: forget).font(K.caption).foregroundStyle(K.tertiary).buttonStyle(.plain)
                }
                .padding(.horizontal, K.gutter).padding(.top, 18).padding(.bottom, 4)
                ForEach(recent, id: \.self) { t in
                    Button { Haptics.tap(); pick(t) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(K.tertiary)
                            Text(t).font(K.row).foregroundStyle(K.text)
                            Spacer()
                            Image(systemName: "arrow.up.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(K.tertiary)
                        }
                        .padding(.horizontal, K.gutter).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let s = model.snapshot {
                let picks = SearchIdeas.thisWeek(s.feed, me: s.me.id, today: Stamp.today())
                    .compactMap { p in s.work(p.workId).map { (p, $0) } }
                if !picks.isEmpty {
                    Text("Your people this week").font(K.caption).textCase(.uppercase).tracking(0.5).foregroundStyle(K.secondary)
                        .padding(.horizontal, K.gutter).padding(.top, 24).padding(.bottom, 10)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(picks, id: \.0.workId) { item in
                                let p = item.0, w = item.1
                                NavigationLink(value: w) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Poster(work: w, width: 96, radius: 6)
                                            .overlay(alignment: .bottomLeading) {
                                                FaceStack(people: p.who.prefix(3).map { s.person($0) })
                                                .padding(6)
                                            }
                                        Text(w.title).font(K.sub).foregroundStyle(K.text).lineLimit(2)
                                            .multilineTextAlignment(.leading).frame(width: 96, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, K.gutter)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            Text("Type a title, who made it, or someone's handle.").font(K.sub).foregroundStyle(K.tertiary)
                .padding(.horizontal, K.gutter).padding(.top, 24)
        }
    }
}
