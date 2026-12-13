import SwiftUI

/// Settings, opened from the account menu: who is signed in, the app's
/// version, and deleting the account.
struct SettingsView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(JobStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var confirmingDeletion = false
    @State private var isDeleting = false
    @State private var deletionError: String?

    private var email: String? {
        if case let .signedIn(email) = auth.state { email } else { nil }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Email", value: email ?? "Unknown")
                }

                Section("About") {
                    LabeledContent("Version", value: version)
                }

                Section {
                    Button(role: .destructive) {
                        confirmingDeletion = true
                    } label: {
                        HStack {
                            Label("Delete Account", systemImage: "trash")
                                .foregroundStyle(.red)
                            if isDeleting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isDeleting)
                } footer: {
                    Text("Permanently deletes your account and every application, interview and note in it, from all your devices.")
                }
            }
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Delete your account?", isPresented: $confirmingDeletion) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Account", role: .destructive, action: deleteAccount)
            } message: {
                Text(deletionWarning)
            }
            .alert("Couldn't delete your account",
                   isPresented: Binding(get: { deletionError != nil },
                                        set: { if !$0 { deletionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deletionError ?? "")
            }
        }
        .macSheetSize(width: 460, height: 420)
        .interactiveDismissDisabled(isDeleting)
    }

    private var deletionWarning: String {
        let count = store.applications.count
        
        let what = switch count {
        case 0: 
            "your account"
        case 1: 
            "your account and its 1 application"
        default: 
            "your account and all \(count) applications"
        }
        
        return "This permanently deletes \(what) from NextStep. This action cannot be undone. Are you sure?"
    }

    /// On success the session ends, so the root view swaps to sign-in, which
    /// closes this sheet and clears the device's copy of the data.
    private func deleteAccount() {
        isDeleting = true
        Task {
            do {
                try await auth.deleteAccount()
            } catch {
                deletionError = error.localizedDescription
            }
            isDeleting = false
        }
    }
}

#Preview {
    SettingsView().dependencies(.preview())
}
