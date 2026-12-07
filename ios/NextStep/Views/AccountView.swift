import SwiftUI

/// The signed-in account, and where you sign out.
struct AccountView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var confirmingSignOut = false
    @State private var isSigningOut = false
    @State private var errorMessage: String?

    private var email: String? {
        if case let .signedIn(email) = auth.state { email } else { nil }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Email", value: email ?? "—")
                }

                // Confirmation happens in the list rather than in an alert: in this
                // sheet, the alert's non-cancel button never ran its action.
                if confirmingSignOut {
                    Section {
                        Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right",
                               role: .destructive, action: signOut)
                            .disabled(isSigningOut)
                        Button("Cancel") { withAnimation { confirmingSignOut = false } }
                            .disabled(isSigningOut)
                    } header: {
                        Text("Sign out of NextStep?")
                    } footer: {
                        footer(default: "Your applications stay saved to your account. Sign back in to see them.")
                    }
                } else {
                    Section {
                        Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            withAnimation { confirmingSignOut = true }
                        }
                    }
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func footer(default text: String) -> some View {
        if isSigningOut {
            HStack(spacing: 6) {
                ProgressView()
                Text("Signing out…")
            }
        } else if let errorMessage {
            Text(errorMessage).foregroundStyle(.red)
        } else {
            Text(text)
        }
    }

    /// On success the root view swaps to sign-in, which tears down this sheet
    /// and the signed-in app (including its in-memory data).
    private func signOut() {
        isSigningOut = true
        errorMessage = nil
        Task {
            defer { isSigningOut = false }
            do {
                try await auth.signOut()
            } catch {
                errorMessage = "Couldn't sign out: \(error.localizedDescription)"
            }
        }
    }
}

private struct AccountButton: ViewModifier {
    @State private var showingAccount = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Account", systemImage: "person.crop.circle") { showingAccount = true }
                }
            }
            .sheet(isPresented: $showingAccount) {
                AccountView()
                    .presentationDetents([.medium, .large])
            }
    }
}

extension View {
    /// Adds the account button to the leading edge of a tab's navigation bar.
    func accountButton() -> some View {
        modifier(AccountButton())
    }
}

#Preview {
    AccountView().environment(AuthModel())
}
