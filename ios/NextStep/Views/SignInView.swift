import SwiftUI

/// Email and password sign-in. A new account must click the confirmation link
/// Supabase emails before it can sign in.
struct SignInView: View {
    @Environment(AuthModel.self) private var auth

    private enum Mode { case signIn, signUp }
    private enum Field { case email, password }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    /// Set after sign-up: the address the confirmation email went to.
    @State private var confirmationSentTo: String?
    /// Set when sign-in was refused because this address isn't confirmed yet.
    @State private var unconfirmedEmail: String?
    @State private var resendAvailableAt = Date.distantPast
    @FocusState private var focus: Field?

    /// Supabase allows one confirmation email per address every 60 seconds.
    private static let resendDelay: TimeInterval = 60

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    private var emailLooksValid: Bool {
        let parts = trimmedEmail.split(separator: "@")
        return parts.count == 2 && parts[1].contains(".")
    }
    private var canSubmit: Bool { emailLooksValid && password.count >= 6 && !isWorking }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                header

                VStack(spacing: 12) {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .fieldStyle()

                    SecureField(mode == .signIn ? "Password" : "Password (6+ characters)", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { if canSubmit { submit() } }
                        .fieldStyle()
                }

                if let notice = auth.notice {
                    Label(notice, systemImage: "checkmark.seal.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.green.opacity(0.12), in: .rect(cornerRadius: 14))
                }

                if let address = unconfirmedEmail {
                    unconfirmedNotice(for: address)
                } else if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 16) {
                    Button(action: submit) {
                        Group {
                            if isWorking { ProgressView() } else { Text(mode == .signIn ? "Sign In" : "Create Account") }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!canSubmit)

                    Button(mode == .signIn ? "New here? Create an account" : "Have an account? Sign in") {
                        withAnimation {
                            mode = mode == .signIn ? .signUp : .signIn
                            clearMessages()
                        }
                    }
                    .font(.footnote)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: email) { clearMessages() }
        .alert("Confirm your email",
               isPresented: Binding(get: { confirmationSentTo != nil },
                                    set: { if !$0 { confirmationSentTo = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("We sent a confirmation link to \(confirmationSentTo ?? "your email"). Open it on this iPhone to finish signing in.")
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.up.forward.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)
            Text("NextStep")
                .font(.largeTitle.bold())
            Text("Track every application, from submitted to signed.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 48)
    }

    /// Shown when sign-in is refused because the email isn't confirmed yet.
    private func unconfirmedNotice(for address: String) -> some View {
        VStack(spacing: 10) {
            Label("Confirm your email first", systemImage: "envelope.badge")
                .font(.subheadline.weight(.semibold))
            Text("Open the confirmation link we sent to \(Text(address).bold()), then sign in again.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let wait = Int(resendAvailableAt.timeIntervalSince(context.date).rounded(.up))
                Button(wait > 0 ? "Email sent. Resend in \(wait)s" : "Resend confirmation email") {
                    resend(to: address)
                }
                .font(.footnote.weight(.semibold))
                .disabled(wait > 0 || isWorking)
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 14))
    }

    // MARK: Actions

    private func submit() {
        let address = trimmedEmail
        unconfirmedEmail = nil
        auth.clearNotice()
        run {
            switch mode {
            case .signIn:
                do {
                    try await auth.signIn(email: address, password: password)
                } catch where AuthModel.needsConfirmation(error) {
                    withAnimation { unconfirmedEmail = address }
                }
            case .signUp:
                // With confirmation off in Supabase there is a session already,
                // and the root view moves straight into the app.
                switch try await auth.signUp(email: address, password: password) {
                case .signedIn:
                    break
                case .confirmationSent:
                    resendAvailableAt = .now.addingTimeInterval(Self.resendDelay)
                    password = ""
                    mode = .signIn
                    confirmationSentTo = address
                case .alreadyRegistered:
                    password = ""
                    withAnimation { mode = .signIn }
                    message = "An account with this email already exists. Sign in instead."
                    focus = .password
                }
            }
        }
    }

    private func resend(to address: String) {
        run {
            try await auth.resendConfirmation(to: address)
            resendAvailableAt = .now.addingTimeInterval(Self.resendDelay)
        }
    }

    private func clearMessages() {
        message = nil
        unconfirmedEmail = nil
        auth.clearNotice()
    }

    /// Runs an auth call with the spinner on, showing any error on screen.
    private func run(_ work: @escaping () async throws -> Void) {
        focus = nil
        isWorking = true
        message = nil
        Task {
            defer { isWorking = false }
            do {
                try await work()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

private extension View {
    func fieldStyle() -> some View {
        padding().background(.fill.tertiary, in: .rect(cornerRadius: 14))
    }
}

#Preview {
    SignInView().environment(AuthModel())
}
