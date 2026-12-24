import SwiftUI
import RoomsKit

/// what a title page can open over itself
enum TitleSheet: String, Identifiable {
    case addRun, tell, share
    var id: String { rawValue }
}

// MARK: add to a run

/// "Add Heat to a run": your runs (and your rooms' open ones) with a tick where it's
/// already in, one tap each, and a new run with it in at the bottom. No trip to Runs.
struct AddToRunSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var work: Work
    @State private var naming = false
    @State private var newTitle = ""
    @State private var busy: String?

    var body: some View {
        let runs = model.runsFor(work.id)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add \(work.title) to a run").font(.fit(size: 22, weight: .bold)).foregroundStyle(K.text).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(runs.isEmpty ? "You haven't made a run yet" : "Tap to add or take out").font(K.sub).foregroundStyle(K.secondary)
            }
            .padding(.horizontal, K.gutter).padding(.top, 26).padding(.bottom, 14)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(runs) { l in
                        row(l)
                        Hairline().padding(.leading, K.gutter + 64)
                    }
                    if naming {
                        HStack(spacing: 10) {
                            TextField("", text: $newTitle, prompt: Text("Name it").foregroundStyle(K.tertiary))
                                .keynoteField().submitLabel(.done).onSubmit(make)
                            Button("Make it", action: make).buttonStyle(PillButtonStyle(wide: false))
                                .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .padding(.horizontal, K.gutter).padding(.top, 12)
                        Text("Anyone on Print Run can see your runs.").font(K.sub).foregroundStyle(K.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, K.gutter).padding(.top, 8).padding(.bottom, 12)
                    } else {
                        Button { withAnimation(.easeOut(duration: 0.2)) { naming = true } } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "plus").font(.system(size: 18, weight: .bold)).frame(width: 50)
                                Text("New run with \(work.title) in it").font(K.row).lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(K.orange)
                            .padding(.horizontal, K.gutter).padding(.vertical, 16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(K.ground)
        // above the sheet under it, so "Couldn't send" is seen
        .overlay { ToastView(bottom: 24) }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
    }

    private func row(_ l: ListCard) -> some View {
        let me = model.me?.id
        let item = l.items.first { $0.workId == work.id }
        let on = item != nil
        // you can take it off your own run, or off a room's run if you put it there
        let canTake = l.owner == me || item?.addedBy == me
        let n = l.items.count
        return Button {
            guard busy == nil, !on || canTake else { return }
            busy = l.id
            Task {
                if on { await model.removeFromList(l, work.id) } else { await model.addToList(l, work) }
                busy = nil
            }
        } label: {
            HStack(spacing: 14) {
                ListFan(list: l, width: 34).frame(width: 50, alignment: .leading).clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(l.title).font(K.row).foregroundStyle(K.text).lineLimit(2)
                    Text("\(n) · \(l.owner == me ? "yours" : "with " + (model.snapshot?.person(l.owner)?.handle ?? "your room"))")
                        .font(K.sub).foregroundStyle(K.secondary)
                }
                Spacer()
                if busy == l.id {
                    ProgressView().tint(K.secondary).frame(width: 30, height: 30)
                } else {
                    ZStack {
                        Circle().strokeBorder(on ? .clear : K.tertiary, lineWidth: 1.5)
                        if on { Circle().fill(K.orange); Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(K.onOrange) }
                    }
                    .frame(width: 30, height: 30)
                    .opacity(on && !canTake ? 0.5 : 1)
                }
            }
            .padding(.horizontal, K.gutter).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func make() {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        Task { if await model.newList(t, first: work) != nil { newTitle = ""; naming = false } }
    }
}

// MARK: tell someone

/// "Tell someone to watch Heat": your people as faces, your rooms as a whole, a line if you
/// like, Send. It waits in their bell, and yes puts it on their Up next with your name on it.
struct TellSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var work: Work
    @State private var picked: Set<String> = []
    @State private var note = ""
    @State private var sending = false

    var body: some View {
        let people = model.snapshot?.handTo ?? []
        let told = model.snapshot?.toldAbout(work.id) ?? []
        VStack(alignment: .leading, spacing: 18) {
            head
            if people.isEmpty {
                Text("Once you share a room with someone, or you follow each other, you can send them things.")
                    .font(K.body).foregroundStyle(K.secondary)
            } else {
                faces(people, told: told)
                roomChips(told: told)
                noteField
                sendButton
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.ground)
        // above the sheet under it, so "Couldn't send" is seen
        .overlay { ToastView(bottom: 24) }
        .presentationDetents([.height(people.isEmpty ? 260 : 470), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.ground)
    }

    private var head: some View {
        HStack(spacing: 14) {
            Poster(work: work, width: 46, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                Text("Tell someone to \(work.kind.verbTo) \(work.title)").font(.fit(size: 20, weight: .bold)).foregroundStyle(K.text).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text("It goes in their bell, then their Up next, from you").font(K.sub).foregroundStyle(K.secondary)
            }
        }
        .padding(.top, 26)
    }

    private func faces(_ people: [String], told: Set<String>) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(people, id: \.self) { id in face(id, told: told.contains(id)) }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    /// everyone in a room still to tell
    private func roomIds(_ r: Room, told: Set<String>) -> Set<String> {
        guard let s = model.snapshot else { return [] }
        let ids = s.roomMembers.filter { $0.roomId == r.id }.map(\.userId)
        return Set(ids).subtracting([s.me.id]).subtracting(told)
    }

    @ViewBuilder private func roomChips(told: Set<String>) -> some View {
        let rooms = model.snapshot?.rooms ?? []
        if !rooms.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(rooms) { r in roomChip(r, ids: roomIds(r, told: told)) }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func roomChip(_ r: Room, ids: Set<String>) -> some View {
        let all = !ids.isEmpty && ids.isSubset(of: picked)
        return Chip(text: r.name, on: all) {
            Haptics.tap()
            if all { picked.subtract(ids) } else { picked.formUnion(ids) }
        }
        .disabled(ids.isEmpty)
        // everyone in it's been told
        .opacity(ids.isEmpty ? 0.4 : 1)
    }

    private var noteField: some View {
        TextField("", text: $note, prompt: Text("Add a line, if you like").foregroundStyle(K.tertiary), axis: .vertical)
            .lineLimit(1...3)
            .font(K.body).foregroundStyle(K.text).tint(K.orange)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.card))
    }

    private var sendButton: some View {
        Button {
            sending = true
            Task {
                if await model.handOver(work, to: Array(picked), note: note) { dismiss() }
                sending = false
            }
        } label: { Text(sendLabel).lineLimit(1) }
        .buttonStyle(PillButtonStyle())
        .disabled(picked.isEmpty || sending)
    }

    private var sendLabel: String {
        let names = picked.compactMap { model.snapshot?.person($0)?.handle }.sorted()
        switch names.count {
        case 0: return "Pick someone"
        case 1: return "Send to \(names[0])"
        case 2: return "Send to \(names[0]) and \(names[1])"
        default: return "Send to \(names.count) people"
        }
    }

    private func face(_ id: String, told: Bool) -> some View {
        let p = model.snapshot?.person(id)
        let on = picked.contains(id)
        return Button {
            guard !told else { return }
            Haptics.tap()
            if on { picked.remove(id) } else { picked.insert(id) }
        } label: {
            VStack(spacing: 6) {
                CharacterView(p, size: 58)
                    .padding(3)
                    .overlay(Circle().strokeBorder(on ? K.orange : .clear, lineWidth: 3))
                    .overlay(alignment: .bottomTrailing) {
                        if told {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(K.secondary)
                                .background(Circle().fill(K.ground))
                        }
                    }
                Text(told ? "sent" : p?.handle ?? "").font(.fit(size: 13, weight: .semibold))
                    .foregroundStyle(on ? K.text : K.secondary).lineLimit(1)
            }
            .frame(width: 68)
            .opacity(told ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(told ? "\(p?.handle ?? "") already sent" : p?.handle ?? "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// a "watch this" in the bell: who, what, their line, and yes or no
struct HandoverAnswer: View {
    @Environment(AppModel.self) private var model
    var note: Note
    var body: some View {
        if let id = note.handoverId, let h = model.snapshot?.handovers.first(where: { $0.id == id }) {
            HStack(spacing: 8) {
                Button { Task { await model.answer(h, yes: true) } } label: { Label("Up next", systemImage: "plus").lineLimit(1) }
                    .font(.fit(size: 14, weight: .semibold)).foregroundStyle(.black)
                    .fixedSize()
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(.white))
                    .buttonStyle(.plain)
                Button { Task { await model.answer(h, yes: false) } } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(K.secondary)
                        .frame(width: 32, height: 32).background(Circle().fill(K.raised))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("No thanks")
            }
            .accessibilityElement(children: .contain)
            .accessibilityHint("Add to Up next, or no thanks")
        }
    }
}
