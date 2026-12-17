import SwiftUI
import RoomsKit

/// One search over films and shows (TMDB), books (Open Library) and games (IGDB): what you
/// already know first, then the sources, then "Directed by …" when a name was typed
/// (doSearch and paintHits in index.html).
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("searchKinds") private var kindsRaw = "film,tv,book,game"
    @State private var term = ""
    @State private var result = SearchResult()
    @State private var searching = false
    @State private var searched = ""
    /// handles like what was typed (find_people)
    @State private var people: [Profile] = []
    @FocusState private var focused: Bool
    @State private var forPeople = false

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
                        Button { term = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(K.tertiary) }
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
                        Chip(text: k.plural, on: kinds.contains(k)) { toggle(k) }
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
                    if searching && result.hits.isEmpty {
                        ProgressView().tint(K.secondary).frame(maxWidth: .infinity).padding(.top, 30)
                    } else if !searched.isEmpty && local.isEmpty && result.hits.isEmpty && result.person == nil && people.isEmpty {
                        VStack(spacing: 12) {
                            EmptyFace(size: 56)
                            Text(result.failed.isEmpty ? "Nothing called that." : "Couldn't reach \(result.failed.map(\.plural).joined(separator: " or ")). Try again.")
                                .font(K.body).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(K.gutter).padding(.top, 20)
                    } else if term.trimmingCharacters(in: .whitespaces).count < 2 {
                        Text("Type a title, who made it, or someone's handle.").font(K.body).foregroundStyle(K.secondary).padding(K.gutter)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: term + "|" + kindsRaw) { await search() }
        .onAppear {
            if model.peopleSearch { forPeople = true; model.peopleSearch = false }
            if let words = model.searchPrefill { term = words; model.searchPrefill = nil }
            else if model.launch.screen == .search, term.isEmpty { term = "mann" } else { focused = true }
        }
    }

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
        guard t.count >= 2 else { result = SearchResult(); searched = ""; people = []; return }
        try? await Task.sleep(for: .milliseconds(320))
        guard !Task.isCancelled else { return }
        searching = true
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

/// a search hit: tap for its page; + puts it on Up next; your score if you've logged it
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
                    Button {
                        Task { await model.setUpNext(work, on: !queued) }
                    } label: {
                        Image(systemName: queued ? "checkmark" : "plus")
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(queued ? K.text : .black)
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
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? .black : K.text)
                .padding(.horizontal, 14).frame(height: 34)
                .background(Capsule().fill(on ? .white : K.card))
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
                    CharacterView(person, size: 40)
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
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? K.text : .black)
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
