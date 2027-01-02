import SwiftUI
import RoomsKit

/// The bell (openNotes in index.html): somebody doing something to you, newest first, and
/// each row offering the thing you'd want to do back. What's new since you last looked is
/// marked with a dot; it's all marked seen as it opens.
struct NotesPage: View {
    @Environment(AppModel.self) private var model
    /// the mark as it was when the page opened, so what was new keeps its dot while you read
    @State private var mark: String?

    var body: some View {
        let ns = Notes.together(model.notes)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("What happened").font(K.display).foregroundStyle(K.text)
                    .padding(.horizontal, K.gutter).padding(.top, 54).padding(.bottom, 14)
                if ns.isEmpty {
                    VStack(spacing: 14) {
                        EmptyFace()
                        Text("Nothing yet. When somebody follows you, answers something you wrote, tells you to watch something, or finishes a thing on your Up next, it lands here.")
                            .font(K.body).foregroundStyle(K.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, K.gutter).padding(.top, 20)
                } else {
                    ForEach(Array(ns.enumerated()), id: \.element.id) { i, n in
                        VStack(spacing: 0) {
                            NoteRow(note: n, fresh: n.at > (mark ?? model.noteMark))
                            Divider().overlay(K.hairline).padding(.leading, K.gutter + 52)
                        }
                        .dealIn(i)
                    }
                }
            }
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.load() }
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 14).padding(.top, 6) }
        .onAppear {
            guard mark == nil else { return }
            mark = model.noteMark
            model.notesSeen()
        }
        // what comes in while it's open is being looked at
        .onChange(of: model.freshNotes) { _, n in if n > 0 { model.notesSeen() } }
    }
}

private struct NoteRow: View {
    @Environment(AppModel.self) private var model
    var note: Note
    var fresh: Bool

    var body: some View {
        let s = model.snapshot
        let person = s?.person(note.personId)
        let work = note.workId.flatMap { s?.work($0) }
        HStack(alignment: .center, spacing: 12) {
            NavigationLink(value: PersonRef(id: note.personId)) {
                CharacterView(person, size: FaceSize.row)
            }
            .buttonStyle(.plain)
            Group {
                if note.kind == .reply || note.kind == .react, let e = (s?.mine ?? []).first(where: { $0.id == note.entryId }) ?? s?.myParts.first(where: { $0.id == note.entryId }) {
                    // to the log they answered, where you can answer back
                    NavigationLink { EntryView(entry: e).environment(\.pushed, true) } label: { words(person, work) }
                } else if let work {
                    NavigationLink(value: work) { words(person, work) }
                } else {
                    NavigationLink(value: PersonRef(id: note.personId)) { words(person, nil) }
                }
            }
            .buttonStyle(.plain)
            if note.kind == .handover {
                HandoverAnswer(note: note)
            } else if note.kind == .follow {
                let on = model.following(note.personId)
                Button(on ? "Following" : "Follow back") { Task { await model.setFollow(note.personId, on: !on) } }
                    .font(.fit(size: 14, weight: .semibold)).foregroundStyle(on ? K.text : K.onPill)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background { if on { Capsule().fill(K.raised) } else { Color.clear.small(Capsule()) } }
                    .buttonStyle(.plain)
            } else if let work {
                // things finished together each open from their own cover
                HStack(spacing: -14) {
                    ForEach([work] + note.others.prefix(1).compactMap { s?.work($0) }) { w in
                        NavigationLink(value: w) {
                            Poster(work: w, width: 34, radius: 4)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(K.ground).padding(-2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(w.title)")
                    }
                }
            }
        }
        .padding(.horizontal, K.gutter).padding(.vertical, 12)
        .overlay(alignment: .leading) {
            if fresh { Circle().fill(K.orange).frame(width: 7, height: 7).padding(.leading, 7).accessibilityLabel("New") }
        }
    }

    private func words(_ p: Profile?, _ w: Work?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            (Text(p?.handle ?? "somebody").fontWeight(.semibold).foregroundColor(K.text)
             + Text(" " + Notes.line(note, title: w?.title, other: note.others.first.flatMap { model.snapshot?.work($0)?.title })).foregroundColor(K.text.opacity(0.85)))
                .font(.fit(size: 15)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            if let n = note.note, !n.isEmpty {
                Text("“\(n)”").font(.fit(size: 14)).foregroundStyle(K.secondary).lineLimit(3)
            }
            Text(Said.ago(note.at)).font(K.sub).foregroundStyle(K.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
