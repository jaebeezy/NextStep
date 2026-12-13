import SwiftUI

/// The account button at the leading edge of each tab's navigation bar: a menu
/// showing who is signed in, Settings (where the account can be deleted), and
/// Sign Out behind a confirmation alert.
///
/// The alert is attached to the tab itself rather than shown from a sheet: in an
/// earlier sheet-based version, the alert's Sign Out button never ran its action.
private struct AccountButton: ViewModifier {
    @Environment(AuthModel.self) private var auth

    @State private var confirmingSignOut = false
    @State private var showingSettings = false
    @State private var signOutError: String?

    private var email: String? {
        if case let .signedIn(email) = auth.state { email } else { nil }
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .barLeading) {
                    Menu("Account", systemImage: "person.crop.circle") {
                        Section(email ?? "Signed in") {
                            Button("Settings", systemImage: "gearshape") { showingSettings = true }
                            Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right",
                                   role: .destructive) { confirmingSignOut = true }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .alert("Sign out of NextStep?", isPresented: $confirmingSignOut) {
                Button("Cancel", role: .cancel) {}
                Button("Sign Out", role: .destructive, action: signOut)
            } message: {
                Text("Your applications stay saved to your account. Sign back in to see them.")
            }
            .alert("Couldn't sign out",
                   isPresented: Binding(get: { signOutError != nil },
                                        set: { if !$0 { signOutError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(signOutError ?? "")
            }
    }

    /// On success the root view swaps to sign-in, which tears down the signed-in
    /// app (including its in-memory data).
    private func signOut() {
        Task {
            do {
                try await auth.signOut()
            } catch {
                signOutError = error.localizedDescription
            }
        }
    }
}

extension View {
    /// Adds the account menu to the leading edge of a tab's navigation bar.
    func accountButton() -> some View {
        modifier(AccountButton())
    }
}
