import SwiftUI
import RoomsKit

/// Sign in (renderAuth in index.html): email and password, or a six-digit code by email.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var codeSentTo: String?
    @State private var message: String?
    @State private var busy = false
    @FocusState private var focus: Field?

    enum Field { case email, password, code }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PrintRunMark().padding(.top, 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Everything you finish,").foregroundColor(K.text)
                    Text("with ").foregroundColor(K.text) + Text("your people.").foregroundColor(K.orange)
                }
                .font(.fit(size: 36, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)

                Text("Log the films, shows, books and games you finish, see what your people made of them, and find the next thing.")
                    .font(.fit(size: 17)).foregroundStyle(K.secondary)
                    .padding(.top, 16)

                if let to = codeSentTo { codeStep(to) } else { passwordStep }

                if let message {
                    Text(message).font(.fit(size: 15, weight: .medium)).foregroundStyle(K.text)
                        .padding(.top, 16).transition(.opacity)
                        .accessibilityIdentifier("authMessage")
                }

                Text("By making an account or signing in, you agree to the [terms of use](https://dontdateleos.github.io/Rooms/terms.html), including no tolerance for abuse or objectionable content, and to [how your data is handled](https://dontdateleos.github.io/Rooms/privacy.html).")
                    .font(.fit(size: 12)).foregroundStyle(K.tertiary).tint(K.secondary)
                    .padding(.top, 28)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(.easeInOut(duration: 0.2), value: codeSentTo)
        .animation(.easeInOut(duration: 0.2), value: message)
        // signed in, but your page couldn't be fetched: say so, or it looks like nothing happened
        .onChange(of: model.loadError, initial: true) { _, e in if let e { message = e } }
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("", text: $email, prompt: Text("Email").foregroundStyle(K.tertiary))
                .textContentType(.emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: .email).submitLabel(.next)
                .onSubmit { focus = .password }
                .keynoteField()
            SecureField("", text: $password, prompt: Text("Password, at least eight characters").foregroundStyle(K.tertiary))
                .textContentType(.password)
                .focused($focus, equals: .password).submitLabel(.go)
                .onSubmit { Task { await withPassword(make: false) } }
                .keynoteField()

            Button("Sign in") { Task { await withPassword(make: false) } }
                .buttonStyle(.pill).padding(.top, 10)
            Button("Make an account") { Task { await withPassword(make: true) } }
                .buttonStyle(.greyPill)
            Button("Forgot it? Get a code by email") { Task { await sendCode() } }
                .buttonStyle(.quiet).frame(maxWidth: .infinity).padding(.top, 8)
        }
        .disabled(busy)
        .padding(.top, 32)
    }

    private func codeStep(_ to: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The six digits we emailed to \(to)").font(K.sub).foregroundStyle(K.secondary)
            TextField("", text: $code, prompt: Text("000000").foregroundStyle(K.tertiary))
                .textContentType(.oneTimeCode).keyboardType(.numberPad)
                .font(.fit(size: 28, weight: .semibold).monospacedDigit())
                .focused($focus, equals: .code)
                .onChange(of: code) { _, v in
                    let d = String(v.filter(\.isNumber).prefix(6)); if d != v { code = d }
                    if d.count == 6 { Task { await verify(to) } }
                }
                .keynoteField()
            Button("Sign in") { Task { await verify(to) } }
                .buttonStyle(.pill).padding(.top, 10)
            Button("Send it again") { Task { code = ""; await sendCode(); if message == nil { message = "Sent again." } } }
                .buttonStyle(.greyPill)
            Button("Use my password instead") { codeSentTo = nil; code = ""; message = nil }
                .buttonStyle(.quiet).frame(maxWidth: .infinity).padding(.top, 8)
        }
        .disabled(busy)
        .padding(.top, 32)
        .onAppear { focus = .code }
    }

    // MARK: doing it

    private func withPassword(make: Bool) async {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty else { message = "Your email first."; focus = .email; return }
        guard password.count >= 8 else { message = "At least eight characters."; focus = .password; return }
        busy = true; message = make ? "Making it…" : "Signing in…"
        defer { busy = false }
        do {
            let s = model.service
            switch try await (make ? s.signUp(email: e, password: password) : s.signIn(email: e, password: password)) {
            case .confirmByEmail: message = "Check your email to confirm the account, then sign in."
            case .signedIn(let id): message = nil; Haptics.done(); await model.enter(userId: id)
            }
        } catch {
            Haptics.nope(); message = RoomsError.plain(error)
        }
    }

    private func sendCode() async {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty else { message = "Your email first."; focus = .email; return }
        busy = true; message = "Sending…"
        defer { busy = false }
        do { try await model.service.sendCode(email: e); message = nil; codeSentTo = e }
        catch { message = RoomsError.plain(error) }
    }

    private func verify(_ to: String) async {
        guard code.count == 6, !busy else { if code.count != 6 { message = "Six digits." }; return }
        busy = true; message = "Checking…"
        defer { busy = false }
        do {
            if case .signedIn(let id) = try await model.service.verifyCode(email: to, code: code) {
                message = nil; Haptics.done(); await model.enter(userId: id)
            }
        } catch {
            Haptics.nope(); message = RoomsError.plain(error); code = ""
        }
    }
}

/// Signed in, no profile yet: pick the handle your people will know you by (renderClaim).
struct ClaimView: View {
    @Environment(AppModel.self) private var model
    var userId: String
    @State private var handle = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("One more").foregroundStyle(K.text)
                Text("thing.").foregroundStyle(K.orange)
            }
            .font(.fit(size: 40, weight: .bold))
            .padding(.top, 56)
            Text("Pick the handle your people will know you by. Lowercase, no spaces. It stays yours.")
                .font(.fit(size: 17)).foregroundStyle(K.secondary).padding(.top, 16)
            HStack(spacing: 2) {
                Text("@").foregroundStyle(K.tertiary)
                TextField("", text: $handle, prompt: Text("handle").foregroundStyle(K.tertiary))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: handle) { _, v in let l = v.lowercased(); if l != v { handle = l } }
                    .onSubmit { Task { await claim() } }
            }
            .keynoteField().padding(.top, 32)
            Button("Start my run") { Task { await claim() } }
                .buttonStyle(.pill).padding(.top, 20).disabled(busy)
            if let message {
                Text(message).font(.fit(size: 15, weight: .medium)).foregroundStyle(K.text).padding(.top, 16)
            }
            Spacer()
            Button("Sign out") { Task { await model.signOut() } }
                .buttonStyle(.quiet).frame(maxWidth: .infinity).padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
    }

    private func claim() async {
        let h = handle.trimmingCharacters(in: .whitespaces)
        if let p = NameFilter.handleProblem(h) { message = p; Haptics.nope(); return }
        busy = true; message = nil
        defer { busy = false }
        do { let me = try await model.service.claimHandle(userId: userId, handle: h); Haptics.done(); await model.claimed(me) }
        catch { message = RoomsError.plain(error); Haptics.nope() }
    }
}

/// "PRINT RUN 1/1", as the share cards sign off
struct PrintRunMark: View {
    var body: some View {
        (Text("PRINT RUN ").foregroundColor(K.text) + Text("1/1").foregroundColor(K.orange))
            .font(.fit(size: 15, weight: .heavy)).tracking(2.5)
            .accessibilityLabel("Print Run 1 of 1")
    }
}
