import SwiftUI
import RoomsKit

/// Logging something: drag across the stars and let go, and it's logged (Undo is right there).
/// Under the stars, one set of bubbles whose question and words follow your score
/// (`Reasons`), pick as many as you like, with the people who made it in the same set, and a
/// word if you want. Everything you add is saved as you go: there's no Save button. Changing
/// a log also has a card at the end: where you watched it, who sees it, and Delete.
struct LogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var target: LogTarget

    @State private var score = 0
    @State private var loved: [String] = []
    @State private var note = ""
    @State private var day = Date()
    @State private var ctx: [String: JSONValue] = [:]
    @State private var who: Who = .all
    @State private var other = ""
    @State private var addingOther = false
    @State private var message: String?
    @State private var bounce = 0
    @State private var confirmDelete = false
    @State private var pickingDay = false
    /// the log this sheet made when you let go of the stars
    @State private var logged: Entry?
    /// no signal when you let go: the log waits on the phone, and the rest can't follow it
    @State private var queued = false
    /// the new log's own id, the same however many times it takes to send
    @State private var newId = UUID().uuidString.lowercased()
    @State private var saving = false
    @State private var again = false
    @State private var later: Task<Void, Never>?
    @State private var gone = false
    /// it waited on the phone and went from there, which told your rooms
    @State private var told = false
    /// changed since it was last saved, and saved at all since it opened
    @State private var pending = false
    @State private var touched = false
    /// the edit's own values are in: changes from here on are yours
    @State private var filled = false
    /// "jumped the shark" was picked for you (and you haven't taken it off)
    @State private var sharkAuto = false
    @State private var sharkOff = false
    @FocusState private var noteFocused: Bool

    /// a new log starts with everyone (the owner's pick); your rooms or just you is a tap
    enum Who: String, CaseIterable {
        case all = "Everyone", room = "My rooms", me = "Just me"
        var told: String { self == .all ? "for everyone" : self == .room ? "for your rooms" : "just for you" }
        var seen: String {
            switch self {
            case .all: "Everyone on Print Run can see this."
            case .room: "Only people in your rooms can see this."
            case .me: "Only you can see this."
            }
        }
    }

    private var w: Work { target.work }
    private var edit: Entry? { target.edit }
    /// what a change is saved onto: the log made here, or the one being changed
    private var current: Entry? { logged ?? edit }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let p = target.pick, logged == nil, !queued {
                    Text("From \(p.sender). Check it, then log it.")
                        .font(.fit(size: 13, weight: .semibold)).foregroundStyle(K.orangeText)
                        .padding(.bottom, -12)
                }
                header
                stars
                if logged != nil || queued { loggedBar.transition(.move(edge: .top).combined(with: .opacity)) }
                if score > 0 || edit != nil { whenRow }
                if score > 0 {
                    reasons
                    noteBox
                }
                if edit != nil { howAndWho }
                if let message { Text(message).font(K.sub).foregroundStyle(K.orangeText) }
                footer
            }
            .padding(.horizontal, K.gutter)
            .padding(.top, 26)
            .padding(.bottom, 30)
            .animation(.spring(duration: 0.35), value: score > 0)
            .animation(.spring(duration: 0.35), value: logged?.id)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(K.ground)
        .presentationDragIndicator(.visible)
        .presentationBackground(K.sheet).page()
        .presentationDetents([.large])
        .onAppear(perform: fillFromEdit)
        .onChange(of: loved) { _, _ in soon(0.5) }
        .onChange(of: note) { _, _ in soon(1.2) }
        .onChange(of: day) { _, _ in soon(0.3) }
        .onChange(of: ctx) { _, _ in soon(0.3) }
        .onChange(of: who) { _, _ in soon(0.3) }
        .onDisappear(perform: leave)
        .confirmationDialog("Delete this log?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let edit else { return }
                gone = true
                dismiss()
                Task { await model.deleteLog(edit) }
            }
        }
    }

    // MARK: parts

    /// a season or episode is shown under its show: "Slow Horses", "Season 3", with the
    /// show's cover, not a blank one and the word TV
    private var show: Work? {
        guard let p = PartID(w.id) else { return nil }
        return target.parents.first { $0.id == p.show } ?? model.snapshot?.work(p.show)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Poster(work: w.cover == nil ? (show ?? w) : w, width: 54, radius: 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(show?.title ?? w.title).font(.fit(size: 20, weight: .bold)).foregroundStyle(K.text).lineLimit(2)
                Text(show != nil ? w.title : subline(w)).font(K.sub).foregroundStyle(K.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var stars: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                StarDrag(score: $score, changed: { bounce += 1 }, ended: released)
                // your face answers the stars: loving it blinks twice, middling glances, low blinks
                CharacterView(model.me, size: FaceSize.card, cue: bounce, cueMove: score >= 8 ? .boing : score >= 5 ? .wig : .sq, poke: true)
                    .accessibilityHidden(true)
            }
            // once the logged bar says "Logged · 4★", the stars don't say it again above it
            if logged == nil && !queued {
            let theirs = target.copy.map { $0.score == score } == true
            Text(score == 0 ? "Press and drag across the stars. Let go and it's logged \(who.told)."
                 : theirs ? "\(Score.label(score)), as \(model.name(target.copy?.userId ?? "") ?? "they") gave it. Drag to make it yours." : Score.label(score))
                .font(score == 0 || theirs ? K.sub : .fit(size: 15, weight: .bold))
                .foregroundStyle(score == 0 || theirs ? K.secondary : K.text)
                .monospacedDigit()
            }
        }
    }

    /// logged the moment you let go, with Undo beside it
    private var loggedBar: some View {
        HStack(spacing: 12) {
            Image(systemName: queued ? "hourglass" : "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(queued ? K.text : K.onOrange)
                .frame(width: 28, height: 28).background(Circle().fill(queued ? K.raised : K.orange))
            VStack(alignment: .leading, spacing: 2) {
                Text(queued ? "Waiting on your phone · sends when you're back online"
                     : edit != nil ? "Saved · \(Score.label(score))" : "Logged · \(Score.label(score))" + withWho)
                    .font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text)
                    .lineLimit(2).monospacedDigit()
                // the choice is under the words, which can be off the bottom of the screen
                if edit == nil {
                    Text(who.seen).font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if saving { ProgressView().tint(K.secondary) }
            else if (logged != nil || queued) && edit == nil {
                Button("Undo") { Task { await undo() } }
                    .font(.fit(size: 15, weight: .bold)).foregroundStyle(K.orangeText)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
    }

    /// one set of bubbles: the reasons for this many stars, anything you picked before, and the
    /// people who made it (orange). Pick as many as you like
    private var reasons: some View {
        let (list, usual) = Reasons.ordered(Reasons.of(score, kind: w.kind), mine: myLogs)
        let extra = loved.filter { !$0.hasPrefix("person:") && !list.contains($0) }
        let people = Array(peopleOf(w).prefix(5))
        return VStack(alignment: .leading, spacing: 10) {
            (Text(Reasons.question(score)).foregroundColor(K.text)
             + Text("  pick any").font(K.sub).foregroundColor(K.tertiary))
                .font(K.row)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.2), value: Reasons.band(score))
            Wrap(spacing: 8) {
                ForEach(list + extra, id: \.self) { c in
                    Chip(text: c, on: loved.contains(c), dot: usual.contains(c), symbol: Symbols.reason(c)) { toggle(c) }
                }
                ForEach(people, id: \.name) { p in
                    let key = "person:" + p.name
                    Chip(text: p.name, on: loved.contains(key), tint: true) { toggle(key) }
                }
                if addingOther {
                    TextField("", text: $other, prompt: Text("Say it your way").foregroundStyle(K.tertiary))
                        .font(.fit(size: 14, weight: .semibold)).foregroundStyle(K.text).tint(K.orange)
                        .padding(.horizontal, 14).frame(width: 170, height: 34)
                        .background(Capsule().fill(K.card))
                        .submitLabel(.done)
                        .onSubmit(addOther)
                } else {
                    Chip(text: "+ other", on: false) { addingOther = true }
                }
            }
            if sharkAuto, let n = nudge {
                Text("Down \(Score.label(n.score - score)) from Season \(n.season), so \u{201C}\(Reasons.shark)\u{201D} is picked for you. Tap it to take it off.")
                    .font(K.sub).foregroundStyle(K.secondary)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
            }
        }
    }

    /// everything you've logged, for your usual bubbles and the shark nudge
    private var myLogs: [Entry] { (model.snapshot?.mine ?? []) + (model.snapshot?.myParts ?? []) }
    private var nudge: (season: Int, score: Int)? {
        Reasons.sharkNudge(workId: w.id, score: score, mine: myLogs.filter { $0.id != current?.id })
    }
    private var withWho: String {
        guard let c = target.copy else { return "" }
        return " with " + (model.name(c.userId) ?? "them")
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
            Wrap(spacing: 8) {
                Chip(text: Spoiler.hasOne(note) ? "Spoiler hidden" : "Hide a spoiler", on: Spoiler.hasOne(note)) {
                    Haptics.tap()
                    note = Spoiler.toggleWhole(note)
                }
                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                // changing a log has the whole choice, in the card below
                if edit == nil {
                    ForEach([Who.room, .me], id: \.self) { x in
                        Chip(text: x.rawValue, on: who == x) { Haptics.tap(); who = who == x ? .all : x }
                            .accessibilityHint(x.seen)
                    }
                }
            }
            // once it's logged, the bar under the stars says it
            if edit == nil, logged == nil, !queued {
                Text(who.seen).font(K.sub).foregroundStyle(K.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// the day and whether it's a rewatch, one tap each: not everything is logged
    /// the night you finish it
    private var whenRow: some View {
        let cal = Calendar.current
        let isToday = cal.isDateInToday(day), isYesterday = cal.isDateInYesterday(day)
        let rewatch = w.kind.ticks.first { $0.key == "first" }
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Chip(text: "Today", on: isToday) { Haptics.tap(); day = Date() }
                Chip(text: "Yesterday", on: isYesterday) { Haptics.tap(); day = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date() }
                // another day: a calendar, then the date itself once you've picked one
                Button { Haptics.tap(); pickingDay = true } label: {
                    Group {
                        if isToday || isYesterday { Image(systemName: "calendar") }
                        else { Text(day.formatted(.dateTime.day().month(.abbreviated))) }
                    }
                    .font(.fit(size: 14, weight: .semibold)).foregroundStyle(isToday || isYesterday ? K.text : K.onPill)
                    .padding(.horizontal, 13).frame(height: 34)
                    .background(Capsule().fill(isToday || isYesterday ? K.two(0xE2DFD6, 0x1C1C1E) : K.pill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Another day")
                .accessibilityValue(isToday || isYesterday ? "" : day.formatted(date: .long, time: .omitted))
                .popover(isPresented: $pickingDay) {
                    DatePicker("Another day", selection: $day, in: ...Date(), displayedComponents: .date)
                        .labelsHidden().datePickerStyle(.graphical).tint(K.orange)
                        .frame(width: 320).padding(12)
                        .presentationCompactAdaptation(.popover)
                        .preferredColorScheme(Flags.paper ? .light : .dark)
                }
                .onChange(of: day) { _, _ in pickingDay = false }
                if let rewatch {
                    Chip(text: rewatch.b, on: ctx["first"]?.string == rewatch.b) {
                        Haptics.tap()
                        ctx["first"] = ctx["first"]?.string == rewatch.b ? nil : .string(rewatch.b)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .mask(HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 24)
        })
    }

    /// at the end when changing a log: how you watched it and who sees it
    private var howAndWho: some View {
        VStack(alignment: .leading, spacing: 14) {
            // "first" is the Rewatch chip beside the day
            ForEach(w.kind.ticks.filter { $0.key != "first" }, id: \.key) { t in
                HStack(spacing: 8) {
                    ForEach([t.a, t.b], id: \.self) { label in
                        Chip(text: label, on: ctx[t.key]?.string == label, ground: K.raised) {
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
                .font(.fit(size: 15, weight: .semibold)).foregroundStyle(.red)
        }
        .card()
    }

    private var footer: some View {
        VStack(spacing: 16) {
            if logged != nil || queued || edit != nil {
                Button("Done") { dismiss() }
                    .buttonStyle(.pill)
            } else if let p = target.pick {
                HStack(spacing: 10) {
                    Button("Log it") { released() }.buttonStyle(.pill).disabled(score == 0 || saving)
                    Button("Not this") {
                        gone = true
                        dismiss()
                        Task { await model.decidePick(p, taken: false) }
                    }
                    .buttonStyle(GreyPillButtonStyle(wide: false))
                }
            } else if target.copy != nil {
                HStack(spacing: 10) {
                    Button("Log it") { released() }.buttonStyle(.pill).disabled(score == 0 || saving)
                    Button("Not now") { gone = true; dismiss() }.buttonStyle(GreyPillButtonStyle(wide: false))
                }
            } else {
                HStack(spacing: 6) {
                    Button("Still \(w.kind.nowVerb.lowercased()) it") {
                        // an episode means the show, and somewhere you've already said you're up to stays
                        let work = show ?? w
                        gone = true
                        dismiss()
                        if model.snapshot?.myNow(work.id) == nil { Task { await model.startNow(work) } }
                    }
                    Text("·").foregroundStyle(K.tertiary)
                    Button("Not now") { gone = true; dismiss() }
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
        } else if let p = target.pick {
            // your AI's log: filled in, and logged only when you say so
            score = p.score ?? 0
            note = p.note ?? ""
            if let d = Stamp.date(p.day) { day = d }
        } else if let c = target.copy {
            // Me too: their stars and bubbles to start from. Logged when you say so, or when you
            // drag your own, so a tap never puts their score down as yours
            score = c.score
            loved = (c.loved ?? [])
            ctx["with"] = .string(c.userId)
        } else if model.launch.screen == .sharknudge {
            score = 4
            released()
        } else if model.launch.screen == .log || model.launch.screen == .logday {
            // CI's picture of the sheet part way through: logged, with a few bubbles picked
            score = 8; loved = ["the acting", "kept me hooked", "person:Al Pacino"]
            Task { await save() }
            if model.launch.screen == .logday { Task { try? await Task.sleep(for: .seconds(2.5)); pickingDay = true } }
        }
        Task { @MainActor in await Task.yield(); filled = true }
    }

    private func toggle(_ c: String) {
        Haptics.tap()
        if c == Reasons.shark && loved.contains(c) { sharkOff = true; sharkAuto = false }
        if loved.contains(c) { loved.removeAll { $0 == c } } else { loved.append(c) }
    }

    private func addOther() {
        let t = other.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        addingOther = false; other = ""
        guard !t.isEmpty else { return }
        if NameFilter.willNotPost(t) { message = "That word doesn't go up here. Say it another way."; return }
        let c = String(t.prefix(40))
        if !loved.contains(c) { loved.append(c) }
    }

    /// your finger's off the stars: pick "jumped the shark" for a season well below your best
    /// one (or take it back off if the stars went back up), then save
    private func released() {
        if nudge != nil {
            if !sharkOff && !loved.contains(Reasons.shark) { loved.append(Reasons.shark); sharkAuto = true }
        } else if sharkAuto {
            loved.removeAll { $0 == Reasons.shark }; sharkAuto = false
        }
        later?.cancel()
        Task { await save() }
    }

    /// a change saves itself a moment after you stop making it
    private func soon(_ seconds: Double) {
        guard filled, current != nil || queued else { return }
        pending = true
        later?.cancel()
        later = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    /// whatever hasn't saved yet goes as the sheet closes; a new log flies to your Library
    private func leave() {
        guard !gone else { return }
        gone = true
        // new stars on an old log: its place in your ranking moves with them
        let rerate = !queued && score > 0 && edit.map { $0.score != score } == true
        let id = w.id
        // a new log, once its words are in: your rooms hear about it, unless it's just for you
        let work = w
        let stars = score, words = note, on = Stamp.today(day), justMe = who == .me
        later?.cancel()
        Task {
            // the first save can still be going: wait for it, so its words go in and it's told
            let until = Date().addingTimeInterval(30)
            while saving, Date() < until { try? await Task.sleep(for: .milliseconds(80)) }
            if pending { await save(closing: true) }
            let new = logged != nil && edit == nil && !told
            if rerate { await model.rerated(id) } else if touched { await model.load() }
            if new { model.tellRooms(work, score: stars, note: words, day: on, justMe: justMe) }
        }
        if logged != nil && !PartID.isPart(w.id) { model.flight = logged?.work ?? w }
    }

    private func save(closing: Bool = false) async {
        guard score > 0 else { return }
        if saving { again = true; return }
        message = nil
        var context = ctx
        if let e = edit, e.score != score { context["was"] = .number(Double(e.score)); context["fixed"] = .string(Stamp.today()) }
        let draft = EntryDraft(workId: w.id, ratedOn: Stamp.today(day), score: score,
                               note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                               loved: loved, context: context, roomOnly: who == .room,
                               isPrivate: who == .me, id: edit == nil && logged == nil ? newId : nil)
        if let p = draft.problem { Haptics.nope(); if closing { model.say(p) } else { message = p }; return }
        // no signal when you logged it: what you add waits with it
        pending = false
        if queued {
            if model.outbox.update(work: w.id, draft: draft) { return }
            // it went while the sheet was open: the rest goes onto the log itself
            guard let e = model.outbox.sent[w.id] else { return }
            logged = e; queued = false; told = true
        }
        touched = touched || current != nil
        saving = true
        do {
            let e = try await model.saveLog(draft, work: w, parents: target.parents, edit: current, quiet: true)
            if let e { if edit == nil { logged = e } } else if current == nil { queued = true }
            if let p = target.pick, logged != nil || queued, model.picks.contains(where: { $0.id == p.id }) {
                await model.decidePick(p, taken: true)
            }
        } catch {
            // still to save: the next change, or closing the sheet, tries it again
            pending = current != nil
            if closing || gone { Haptics.nope(); model.say(current == nil ? "Couldn't save your log of \(w.title)" : "Couldn't save that change") }
            else { Haptics.nope(); message = RoomsError.plain(error) }
        }
        saving = false
        if again { again = false; await save(closing: closing) }
    }

    private func undo() async {
        later?.cancel()
        guard logged != nil || queued else { return }
        saving = true
        let back = await model.undoQuietLog()
        saving = false
        guard back else { return }
        pending = false; touched = false; newId = UUID().uuidString.lowercased()
        withAnimation { logged = nil; queued = false; score = 0; loved = []; note = ""; ctx = [:]; day = Date(); who = .all }
    }
}

/// five stars you press and drag across, in half stars (dragStars in index.html)
struct StarDrag: View {
    @Binding var score: Int
    var changed: () -> Void
    /// your finger's come off: the score is chosen
    var ended: () -> Void = {}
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
        }.onEnded { _ in ended() })
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue(score == 0 ? "Not rated" : "\(Score.stars(score)) stars")
        .accessibilityAdjustableAction { d in
            switch d {
            // the first swipe gives a whole star; nothing is logged until "Log it", so
            // swiping through half stars doesn't log each one
            case .increment: score = score == 0 ? 2 : min(10, score + 1)
            case .decrement: score = max(1, score - 1)
            default: break
            }
        }
        .accessibilityAction(named: "Log it") { if score > 0 { ended() } }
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
