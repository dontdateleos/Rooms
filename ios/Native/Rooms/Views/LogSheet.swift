import SwiftUI
import RoomsKit

/// Logging something (openLog in index.html, the pillars version): drag across the stars,
/// then, if you like, what you loved, who in particular, and a word about it. Save appears
/// once it's rated. Changing a log also opens "When and how": the day, the ticks, who sees it.
struct LogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var target: LogTarget

    @State private var score = 0
    @State private var loved: [String] = []
    @State private var note = ""
    @State private var day = Date()
    @State private var ctx: [String: JSONValue] = [:]
    @State private var who: Who = .room
    @State private var other = ""
    @State private var addingOther = false
    @State private var saving = false
    @State private var message: String?
    @State private var bounce = 0
    @State private var confirmDelete = false
    @FocusState private var noteFocused: Bool

    enum Who: String, CaseIterable { case all = "Everyone", room = "My rooms", me = "Just me" }

    private var w: Work { target.work }
    private var edit: Entry? { target.edit }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                stars
                if score > 0 {
                    lovedPicker
                    peoplePicker
                    noteBox
                }
                if edit != nil { whenAndHow }
                if let message { Text(message).font(K.sub).foregroundStyle(K.orange) }
                footer
            }
            .padding(.horizontal, K.gutter)
            .padding(.top, 26)
            .padding(.bottom, 30)
            .animation(.spring(duration: 0.35), value: score > 0)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(K.ground)
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
        .presentationDetents([.large])
        .onAppear(perform: fillFromEdit)
        .confirmationDialog("Delete this log?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let edit else { return }
                dismiss()
                Task { await model.deleteLog(edit) }
            }
        }
    }

    // MARK: parts

    private var header: some View {
        HStack(spacing: 14) {
            Poster(work: w, width: 54, radius: 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).font(.system(size: 20, weight: .bold)).foregroundStyle(K.text).lineLimit(2)
                Text(subline(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var stars: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                StarDrag(score: $score) { bounce += 1 }
                // your face answers the stars: loving it boings, middling wiggles, low squishes down
                CharacterView(model.me, size: FaceSize.card, cue: bounce, cueMove: score >= 8 ? .boing : score >= 5 ? .wig : .sq, poke: true)
                    .accessibilityHidden(true)
            }
            Text(score == 0 ? "Press and drag across the stars" : Score.label(score))
                .font(score == 0 ? K.sub : .system(size: 15, weight: .bold))
                .foregroundStyle(score == 0 ? K.secondary : K.text)
                .monospacedDigit()
        }
    }

    private var lovedPicker: some View {
        let craft = w.kind.craft
        let extra = loved.filter { !$0.hasPrefix("person:") && !craft.contains($0) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("What did you love? pick one").font(K.row).foregroundStyle(K.text)
            Wrap(spacing: 8) {
                ForEach(craft + extra, id: \.self) { c in
                    Chip(text: c, on: loved.contains(c)) { pick(c) }
                }
                if addingOther {
                    TextField("", text: $other, prompt: Text("Something else").foregroundStyle(K.tertiary))
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(K.text).tint(K.orange)
                        .padding(.horizontal, 14).frame(width: 170, height: 34)
                        .background(Capsule().fill(K.card))
                        .submitLabel(.done)
                        .onSubmit(addOther)
                } else {
                    Chip(text: "+ Something else", on: false) { addingOther = true }
                }
            }
        }
    }

    private var peoplePicker: some View {
        let people = peopleOf(w)
        return Group {
            if !people.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Anyone in particular?").font(K.row).foregroundStyle(K.text)
                    Wrap(spacing: 8) {
                        ForEach(people, id: \.name) { p in
                            let key = "person:" + p.name
                            Chip(text: p.name, on: loved.contains(key)) {
                                Haptics.tap()
                                if loved.contains(key) { loved.removeAll { $0 == key } }
                                else { loved.removeAll { $0.hasPrefix("person:") }; loved.append(key) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var noteBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if note.isEmpty {
                    Text("Say something about it, if you want").font(K.body).foregroundStyle(K.tertiary)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                }
                TextEditor(text: $note)
                    .font(K.body).foregroundStyle(K.text).tint(K.orange)
                    .scrollContentBackground(.hidden)
                    .focused($noteFocused)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .frame(minHeight: 96)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
            HStack {
                Chip(text: Spoiler.hasOne(note) ? "Spoiler hidden" : "Hide a spoiler", on: Spoiler.hasOne(note)) {
                    Haptics.tap()
                    note = Spoiler.toggleWhole(note)
                }
                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
            }
        }
    }

    /// the folded part: when, how, who sees it (open when changing a log)
    private var whenAndHow: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("When and how").font(K.row).foregroundStyle(K.text)
            DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date)
                .font(K.body).foregroundStyle(K.text).tint(K.orange)
            ForEach(w.kind.ticks, id: \.key) { t in
                HStack(spacing: 8) {
                    ForEach([t.a, t.b], id: \.self) { label in
                        Chip(text: label, on: ctx[t.key]?.string == label) {
                            Haptics.tap()
                            ctx[t.key] = ctx[t.key]?.string == label ? nil : .string(label)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Who sees it").font(K.sub).foregroundStyle(K.secondary)
                Picker("Who sees it", selection: $who) {
                    ForEach(Who.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Button("Delete this log", role: .destructive) { confirmDelete = true }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.red)
        }
        .card()
    }

    private var footer: some View {
        VStack(spacing: 16) {
            if score > 0 {
                Button { Task { await save() } } label: {
                    if saving { ProgressView().tint(.black) } else { Text(edit == nil ? "Save" : "Save changes") }
                }
                .buttonStyle(.pill)
                .disabled(saving)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if edit == nil {
                HStack(spacing: 6) {
                    Button("Still \(w.kind.nowVerb.lowercased()) it") {
                        let work = w
                        dismiss()
                        Task { await model.startNow(work) }
                    }
                    Text("·").foregroundStyle(K.tertiary)
                    Button("Not now") { dismiss() }
                }
                .buttonStyle(.quiet)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: doing

    private func fillFromEdit() {
        if let e = edit {
            score = e.score
            loved = e.loved ?? []
            note = e.note ?? ""
            day = Stamp.date(e.ratedOn) ?? Date()
            if case .object(let o) = e.context { ctx = o }
            who = e.private == true ? .me : e.roomOnly == true ? .room : .all
        } else if model.launch.screen == .log {
            // CI's picture of the sheet part way through
            score = 8; loved = ["the acting"]
        }
    }

    private func pick(_ c: String) {
        Haptics.tap()
        if loved.contains(c) { loved.removeAll { $0 == c } }
        else { loved.removeAll { !$0.hasPrefix("person:") }; loved.append(c) }
    }

    private func addOther() {
        let t = other.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        addingOther = false; other = ""
        guard !t.isEmpty else { return }
        if NameFilter.willNotPost(t) { message = "That word doesn't go up here. Say it another way."; return }
        pick(String(t.prefix(40)))
    }

    private func save() async {
        guard score > 0, !saving else { return }
        message = nil
        var context = ctx
        if let e = edit, e.score != score { context["was"] = .number(Double(e.score)); context["fixed"] = .string(Stamp.today()) }
        let wasPrivate = edit?.private == true
        let draft = EntryDraft(workId: w.id, ratedOn: Stamp.today(day), score: score,
                               note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                               loved: loved, context: context, roomOnly: who == .room,
                               isPrivate: who == .me || wasPrivate ? who == .me : nil)
        if let p = draft.problem { Haptics.nope(); message = p; return }
        saving = true
        do {
            try await model.saveLog(draft, work: w, parents: target.parents, edit: edit)
            dismiss()
        } catch {
            Haptics.nope()
            message = RoomsError.plain(error)
        }
        saving = false
    }
}

/// five stars you press and drag across, in half stars (dragStars in index.html)
struct StarDrag: View {
    @Binding var score: Int
    var changed: () -> Void
    private let size: CGFloat = 40
    private let gap: CGFloat = 6

    var body: some View {
        let fill = Score.fill(score)
        HStack(spacing: gap) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: fill[i] >= 1 ? "star.fill" : fill[i] > 0 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size - 6, weight: .semibold))
                    .foregroundStyle(fill[i] > 0 ? K.orange : K.tertiary)
                    .frame(width: size, height: size)
                    .modifier(Land(on: fill[i] > 0))
                    .modifier(Intro(frames: Moves.starIn, duration: 0.36, delay: 0.12 + Double(i) * 0.06))
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let width = size * 5 + gap * 4
            let s = Score.fromFraction(Double(v.location.x / width))
            if s != score { score = s; Haptics.tap(); changed() }
        })
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue(score == 0 ? "Not rated" : "\(Score.stars(score)) stars")
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: score = min(10, score + 1)
            case .decrement: score = max(1, score - 1)
            default: break
            }
        }
    }
}

/// chips that wrap onto the next line
struct Wrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
        }
    }

    private struct Row { var items: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [], cur = Row()
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if !cur.items.isEmpty && cur.width + spacing + s.width > maxWidth {
                rows.append(cur)
                cur = Row(y: cur.y + cur.height + spacing)
            }
            cur.width += (cur.items.isEmpty ? 0 : spacing) + s.width
            cur.height = max(cur.height, s.height)
            cur.items.append(i)
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}
