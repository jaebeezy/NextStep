import SwiftUI
import Supabase

/// A row in the `company` table.
struct Company: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    var name: String
    var domain: String?
    var industry: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, domain, industry
        case userId = "user_id"
        case createdAt = "created_at"
    }
}

/// What we send when creating a company.
/// id, user_id and created_at are filled in by the database defaults.
struct NewCompany: Encodable {
    let name: String
}

/// A temporary debug screen that proves the app is wired to Supabase:
/// 1. sign up / sign in, 2. write a row, 3. read it back, 4. check another user can't see it.
/// Delete this file once the real app screens exist.
struct ConnectionTestView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var companyName = ""
    @State private var signedInEmail: String?
    @State private var companies: [Company] = []
    @State private var log: [LogLine] = []
    @State private var isBusy = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                writeSection
                readSection
                logSection
            }
            .navigationTitle("Supabase check")
            .disabled(isBusy)
            .overlay { if isBusy { ProgressView() } }
            // Keeps the screen in sync with sign-in / sign-out, including a saved session on launch.
            .task {
                for await (_, session) in supabase.auth.authStateChanges {
                    signedInEmail = session?.user.email
                    if session == nil { companies = [] }
                }
            }
        }
    }

    // MARK: - Sections

    private var accountSection: some View {
        Section("1 · Account") {
            if let signedInEmail {
                LabeledContent("Signed in as", value: signedInEmail)
                Button("Sign out", role: .destructive) {
                    run("Sign out") {
                        try await supabase.auth.signOut()
                        return "Signed out"
                    }
                }
            } else {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password (6+ characters)", text: $password)
                HStack {
                    Button("Sign up") {
                        run("Sign up") {
                            let response = try await supabase.auth.signUp(email: email, password: password)
                            return response.session == nil
                                ? "Account created. Confirm the email, or turn off \"Confirm email\" in the dashboard."
                                : "Account created and signed in"
                        }
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button("Sign in") {
                        run("Sign in") {
                            try await supabase.auth.signIn(email: email, password: password)
                            return "Signed in"
                        }
                    }
                    .buttonStyle(.borderless)
                }
                .disabled(email.isEmpty || password.count < 6)
            }
        }
    }

    private var writeSection: some View {
        Section("2 · Write") {
            TextField("Company name, e.g. Stripe", text: $companyName)
            Button("Add company") {
                let name = companyName.trimmingCharacters(in: .whitespaces)
                run("Insert") {
                    try await supabase
                        .from("company")
                        .insert(NewCompany(name: name))
                        .execute()
                    companyName = ""
                    try await loadCompanies()
                    return "Inserted \"\(name)\""
                }
            }
            .disabled(signedInEmail == nil || companyName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var readSection: some View {
        Section("3 · Read") {
            Button("Load my companies") {
                run("Select") {
                    try await loadCompanies()
                    return "Loaded \(companies.count) row(s)"
                }
            }
            .disabled(signedInEmail == nil)

            if companies.isEmpty {
                Text("No rows loaded").foregroundStyle(.secondary)
            } else {
                ForEach(companies) { company in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(company.name).font(.body)
                        Text("Added \(company.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var logSection: some View {
        Section("Log") {
            if log.isEmpty {
                Text("Results of each action appear here").foregroundStyle(.secondary)
            }
            ForEach(log.reversed()) { line in
                Label(line.text, systemImage: line.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(line.ok ? .green : .red)
                    .font(.footnote)
            }
        }
    }

    // MARK: - Actions

    private func loadCompanies() async throws {
        companies = try await supabase
            .from("company")
            .select()
            .is("deleted_at", value: nil)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Runs an async action, shows a spinner, and writes a green or red line to the log.
    private func run(_ label: String, _ action: @escaping () async throws -> String) {
        Task {
            isBusy = true
            defer { isBusy = false }
            do {
                let message = try await action()
                log.append(LogLine(text: "\(label): \(message)", ok: true))
            } catch {
                log.append(LogLine(text: "\(label) failed: \(error.localizedDescription)", ok: false))
            }
        }
    }
}

private struct LogLine: Identifiable {
    let id = UUID()
    let text: String
    let ok: Bool
}

#Preview {
    ConnectionTestView()
}
