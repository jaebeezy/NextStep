import SwiftUI

struct SignInView: View {
    @Environment(AuthModel.self) private var auth

    private enum Mode { case signIn, signUp }
    private enum Field { case email, password }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var isError = false
    @FocusState private var focus: Field?

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && !isWorking
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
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

                VStack(spacing: 12) {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .padding()
                        .background(.fill.tertiary, in: .rect(cornerRadius: 14))

                    SecureField(mode == .signIn ? "Password" : "Password (6+ characters)", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { if canSubmit { submit() } }
                        .padding()
                        .background(.fill.tertiary, in: .rect(cornerRadius: 14))
                }

                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(isError ? .red : .secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 16) {
                    Button(action: submit) {
                        Group {
                            if isWorking {
                                ProgressView()
                            } else {
                                Text(mode == .signIn ? "Sign In" : "Create Account")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!canSubmit)

                    Button(mode == .signIn ? "New here? Create an account" : "Have an account? Sign in") {
                        withAnimation {
                            mode = mode == .signIn ? .signUp : .signIn
                            message = nil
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
    }

    private func submit() {
        focus = nil
        isWorking = true
        message = nil
        Task {
            defer { isWorking = false }
            do {
                switch mode {
                case .signIn:
                    try await auth.signIn(email: email, password: password)
                case .signUp:
                    if try await auth.signUp(email: email, password: password) {
                        isError = false
                        message = "Check your inbox to confirm your email, then sign in."
                        mode = .signIn
                    }
                }
            } catch {
                isError = true
                message = error.localizedDescription
            }
        }
    }
}

#Preview {
    SignInView().environment(AuthModel())
}
