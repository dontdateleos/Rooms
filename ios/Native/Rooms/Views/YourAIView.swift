import SwiftUI
import UIKit
import RoomsKit

// Your AI (owner's pick B): its own page off Settings. Three steps, whether a new key can
// read your log, the button that makes a key and copies it with the briefing, and the
// keys you've made, each with Revoke. Picks it sends turn up on Home (PickRow).

struct YourAIPage: View {
    @Environment(AppModel.self) private var model
    @AppStorage("aiCanRead") private var canRead = true
    @State private var keys: [AIKey] = []
    @State private var loaded = false
    @State private var missed = false
    @State private var making = false
    @State private var revoking: AIKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Your AI reads what you've logged and suggests what's next. You still decide.")
                    .font(K.body).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "Make a key below. You'll see it once.")
                    step(2, "Paste it into Grok, or any assistant that can make web requests, with the briefing we copy for you.")
                    step(3, "Its picks turn up on Home. Add them or let them go.")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: $canRead) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("It can read my log").font(K.body).foregroundStyle(K.text)
                            Text(canRead ? "Logs, scores, notes, Up next, runs and what's on the go" : "It can only send picks")
                                .font(K.sub).foregroundStyle(K.secondary)
                        }
                    }
                    .tint(K.orange)
                    Hairline()
                    Text("It never sees your people, your rooms or your email, and nothing it sends changes anything until you tap.")
                        .font(K.sub).foregroundStyle(K.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .card(padding: 14)
                Button("Make a key and copy") { making = true }.buttonStyle(.pill)
                if !keys.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Keys").font(K.caption).foregroundStyle(K.secondary)
                        VStack(spacing: 0) {
                            ForEach(Array(keys.enumerated()), id: \.element.id) { i, k in
                                if i > 0 { Hairline() }
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(k.label).font(K.row).foregroundStyle(K.text)
                                        Text(used(k)).font(K.sub).foregroundStyle(K.secondary)
                                    }
                                    Spacer()
                                    Button("Revoke") { revoking = k }.buttonStyle(.quiet)
                                }
                                .padding(.vertical, 10)
                            }
                        }
                        .card(padding: 14)
                    }
                } else if missed {
                    // never "No keys yet" when we couldn't look: one could be out there
                    HStack {
                        Text("Couldn't load your keys.").font(K.sub).foregroundStyle(K.secondary)
                        Spacer()
                        Button("Try again") { Task { await reload() } }.buttonStyle(.quiet)
                    }
                } else if loaded {
                    Text("No keys yet.").font(K.sub).foregroundStyle(K.tertiary)
                }
            }
            .padding(.horizontal, K.gutter).padding(.top, 14).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(K.ground)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(PageBar(title: "Your AI"))
        .task {
            await reload()
            // CI's shot of a key just made
            if model.launch.screen == .aikey { try? await Task.sleep(for: .seconds(0.5)); making = true }
        }
        .sheet(isPresented: $making, onDismiss: { Task { await reload() } }) {
            MakeKeySheet(canRead: canRead)
        }
        .confirmationDialog(revoking.map { "Revoke \($0.label)'s key?" } ?? "", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                            titleVisibility: .visible) {
            Button("Revoke", role: .destructive) {
                guard let k = revoking else { return }
                Task {
                    do { try await model.service.revokeAIKey(k.id); Haptics.tap(); model.say("Revoked. \(k.label) can't get in now.") }
                    catch { model.oops(error, "Couldn't revoke that") }
                    await reload()
                }
            }
        } message: {
            Text("It stops working straight away. Anything it already sent stays on Home until you deal with it.")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.fit(size: 12, weight: .bold)).foregroundStyle(K.text)
                .frame(width: 22, height: 22).background(Circle().fill(K.raised))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            Text(text).font(K.body).foregroundStyle(K.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func used(_ k: AIKey) -> String {
        let can = k.canRead ? "Reads and sends" : "Sends only"
        guard let at = Stamp.date(k.lastUsedAt) else { return "\(can) · never used" }
        return "\(can) · used \(at.formatted(.relative(presentation: .named)))"
    }

    private func reload() async {
        do { keys = try await model.service.aiKeys(); loaded = true; missed = false }
        catch { missed = true }
    }
}

/// name it, make it, copy it: the key is on show this once
struct MakeKeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var canRead: Bool
    @State private var label = "Grok"
    @State private var key: String?
    @State private var busy = false
    @State private var said: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(key == nil ? "A key for your AI" : "Your key").font(K.section).foregroundStyle(K.text)
                .padding(.top, 26)
            if let key {
                Text("Copy it now. Once you close this, it can't be shown again.")
                    .font(K.sub).foregroundStyle(K.secondary)
                Text(key).font(.fit(size: 14, weight: .medium, design: .monospaced)).foregroundStyle(K.text)
                    .textSelection(.enabled)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.raised))
                Text("Name").font(K.caption).foregroundStyle(K.secondary)
                Text(label).font(K.body).foregroundStyle(K.text)
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.raised))
                Button(copied ? "Copied" : "Copy key and briefing") { copy(AI.briefing(key: key, canRead: canRead)) }
                    .buttonStyle(.pill).padding(.top, 4)
                Button("Copy key only") { copy(key) }.buttonStyle(.greyPill)
                Text("Paste it into a new chat with \(label).").font(K.sub).foregroundStyle(K.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                Text("Name it after the assistant, so you know which key is which.")
                    .font(K.sub).foregroundStyle(K.secondary)
                TextField("", text: $label, prompt: Text("Grok").foregroundColor(K.tertiary))
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .font(K.body).foregroundStyle(K.text).tint(K.orange)
                    .padding(.horizontal, 16).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(K.raised))
                    .onChange(of: label) { _, l in if l.count > 40 { label = String(l.prefix(40)) } }
                Text(canRead ? "It can read your log and send picks." : "It can send picks, but not read your log.")
                    .font(K.sub).foregroundStyle(K.secondary)
                Button(busy ? "Making it" : "Make the key") { Task { await make() } }
                    .buttonStyle(.pill).disabled(busy).padding(.top, 4)
            }
            if let said { Text(said).font(K.sub).foregroundStyle(K.orange) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, K.gutter)
        .background(K.card)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(K.card)
        .interactiveDismissDisabled(key != nil && !copied)
        .task {
            if model.launch.screen == .aikey { await make() }
        }
    }

    private func make() async {
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true; said = nil
        do {
            key = try await model.service.makeAIKey(label: l.isEmpty ? "My AI" : l, canRead: canRead)
            if l.isEmpty { label = "My AI" }
            Haptics.done()
        } catch { Haptics.nope(); said = RoomsError.plain(error) }
        busy = false
    }

    private func copy(_ s: String) {
        // a key: on this phone only, and gone from the clipboard in ten minutes
        UIPasteboard.general.setItems([["public.utf8-plain-text": s]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        Haptics.tap()
        copied = true
    }
}

/// what your AI sent, one at a time on Home where "Finished it?" sits (owner's pick 1)
struct PickRow: View {
    @Environment(AppModel.self) private var model
    var pick: AIPick
    var work: Work?
    @State private var busy = false

    private var title: String {
        pick.action == .log ? "Log \(work?.title ?? pick.title) · \(Score.label(pick.score ?? 0))" : (work?.title ?? pick.title)
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let work { Poster(work: work, width: 40, radius: 5).onTapGesture { model.open(.title(work)) } }
                else { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(K.raised).frame(width: 40, height: 60) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(pick.sender) \(pick.action == .log ? "sent a log" : "suggests")")
                    .font(.fit(size: 12, weight: .semibold)).foregroundStyle(K.orange).lineLimit(1)
                Text(title).font(.fit(size: 15, weight: .semibold)).foregroundStyle(K.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(pick.line).font(K.sub).foregroundStyle(K.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            Group {
                if pick.action == .log {
                    Button("Log it", action: take)
                        .font(.fit(size: 13, weight: .semibold)).foregroundStyle(.black).lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(.white))
                        .buttonStyle(.plain)
                } else {
                    QueueButton(on: false, action: take)
                }
            }
            .opacity(busy ? 0.5 : 1)
            .disabled(busy)
            RowX(label: "Not now") { Task { await model.decidePick(pick, taken: false) } }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }

    private func take() {
        busy = true
        Task { await model.takePick(pick); busy = false }
    }
}
