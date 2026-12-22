import SwiftUI
import RoomsKit

/// A run of yours, changed on its own page (the owner's pick, 2B): type over the name, drag to
/// reorder, take things off, add more. Nothing's saved until Done.
struct RunEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var list: ListCard
    var done: () -> Void
    /// what it opened with
    private let was: [String]
    @State private var title: String
    @State private var note: String
    @State private var ranked: Bool
    @State private var open: Bool
    @State private var ends: Bool
    @State private var due: Date
    @State private var works: [Work]
    @State private var saving = false
    @State private var asking = false

    init(list: ListCard, snap: Snapshot, done: @escaping () -> Void) {
        self.list = list
        self.done = done
        let ws = list.workIds.compactMap { snap.work($0) }
        was = ws.map(\.id)
        _title = State(initialValue: list.title)
        _note = State(initialValue: list.note ?? "")
        _ranked = State(initialValue: list.ranked)
        _open = State(initialValue: list.open)
        _ends = State(initialValue: list.due != nil)
        _due = State(initialValue: Stamp.date(list.due) ?? Date().addingTimeInterval(30 * 86400))
        _works = State(initialValue: ws)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { done() }.foregroundStyle(K.secondary)
                Spacer()
                if saving { ProgressView().tint(K.secondary) }
                else { Button("Done", action: save).fontWeight(.bold).foregroundStyle(K.orange) }
            }
            .font(K.body)
            .padding(.horizontal, K.gutter).padding(.top, 26).padding(.bottom, 10)
            List {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("", text: $title, prompt: Text("Name it").foregroundStyle(K.tertiary))
                        .font(K.title).foregroundStyle(K.text).tint(K.orange).submitLabel(.done)
                        .onChange(of: title) { _, t in if t.count > 60 { title = String(t.prefix(60)) } }
                        .accessibilityLabel("Name")
                    Rectangle().fill(K.orange).frame(height: 1.5)
                    TextField("", text: $note, prompt: Text("Add a line about it").foregroundStyle(K.tertiary), axis: .vertical)
                        .lineLimit(1...4).font(K.body).foregroundStyle(K.text).tint(K.orange)
                        .onChange(of: note) { _, t in if t.count > 300 { note = String(t.prefix(300)) } }
                        .accessibilityLabel("A line about it")
                }
                .padding(.vertical, 6)
                .editorRow()

                ForEach(works) { w in
                    HStack(spacing: 12) {
                        Poster(work: w, width: 36, radius: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.title).font(K.row).foregroundStyle(K.text).lineLimit(2)
                            Text([w.kind.label, w.year].compactMap { $0 }.joined(separator: " · ")).font(K.sub).foregroundStyle(K.secondary)
                        }
                    }
                    .listRowBackground(K.ground)
                    .listRowSeparatorTint(K.hairline)
                }
                .onMove { works.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { works.remove(atOffsets: $0) }

                RunAdder { w in
                    if works.contains(where: { $0.id == w.id }) { model.say("It's already on it") } else { works.append(w); Haptics.tap() }
                }
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets())
                .editorRow(inset: false)

                VStack(spacing: 0) {
                    Toggle(isOn: $ranked) { setting("Numbered", "Each one carries its number") }.padding(14)
                    Hairline().padding(.leading, 14)
                    Toggle(isOn: $open) { setting("Your rooms can add", nil) }.padding(14)
                    Hairline().padding(.leading, 14)
                    Toggle(isOn: $ends.animation()) { setting("End date", nil) }.padding(14)
                    if ends {
                        DatePicker("Ends", selection: $due, displayedComponents: .date)
                            .font(K.body).foregroundStyle(K.text).environment(\.colorScheme, .dark)
                            .padding(.horizontal, 14).padding(.bottom, 14)
                    }
                }
                .tint(K.orange)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(K.card))
                .padding(.vertical, 6)
                .editorRow()

                VStack(alignment: .leading, spacing: 22) {
                    Text("Anyone on Print Run can see this run.").font(K.sub).foregroundStyle(K.secondary)
                    Button("Delete this run") { asking = true }
                        .font(K.row).foregroundStyle(.red).buttonStyle(.plain)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.bottom, 30)
                .editorRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // the grips and the minus buttons, there from the start
            .environment(\.editMode, .constant(.active))
        }
        .background(K.ground)
        .disabled(saving)
        .alert("Delete \(list.title)?", isPresented: $asking) {
            Button("Delete it", role: .destructive) { remove() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("It goes for everyone. The things on it stay in your log.")
        }
    }

    private func setting(_ name: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(K.body).foregroundStyle(K.text)
            if let sub { Text(sub).font(K.sub).foregroundStyle(K.secondary) }
        }
    }

    private func save() {
        saving = true
        let run = ThemeList(id: list.id, owner: list.owner, title: title, note: note, ranked: ranked, open: open,
                            due: ends ? Stamp.dayString(due) : nil)
        Task {
            let ok = await model.saveRun(run, card: list, was: was, now: works)
            saving = false
            if ok { done() }
        }
    }

    private func remove() {
        saving = true
        Task {
            guard await model.deleteRun(list) else { saving = false; return }
            dismiss()
            await model.load()
            model.say("Deleted")
        }
    }
}

private extension View {
    func editorRow(inset: Bool = true) -> some View {
        listRowBackground(K.ground).listRowSeparator(.hidden)
            .listRowInsets(inset ? EdgeInsets(top: 0, leading: K.gutter, bottom: 0, trailing: K.gutter) : EdgeInsets())
    }
}
