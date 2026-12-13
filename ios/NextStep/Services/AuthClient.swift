import Foundation
import Supabase

/// The port `AuthModel` signs in through. It speaks in the app's own types,
/// so nothing above it knows about Supabase. `SupabaseAuthClient` is the real
/// implementation; tests and previews pass their own.
protocol AuthClient: AnyObject {
    /// The session each time it changes, starting with the one saved from the
    /// last launch; nil when signed out.
    func sessionChanges() -> AsyncStream<AuthModel.Session?>
    /// Throws `AuthModel.SignInError.emailNotConfirmed` until the user has
    /// clicked the confirmation link emailed at sign-up.
    func signIn(email: String, password: String) async throws
    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthModel.SignUpResult
    func resendConfirmation(to email: String, redirectTo: URL) async throws
    /// Exchanges the code in a confirmation link for a session.
    func session(from url: URL) async throws
    /// Signs out on this device only; other devices stay signed in.
    func signOut() async throws
    /// Deletes the account and everything in it on the server, then signs
    /// out on this device.
    func deleteAccount() async throws
}

/// `AuthClient` over Supabase Auth.
final class SupabaseAuthClient: AuthClient {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func sessionChanges() -> AsyncStream<AuthModel.Session?> {
        let changes = client.auth.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await (_, session) in changes {
                    continuation.yield(session.map { AuthModel.Session(email: $0.user.email) })
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func signIn(email: String, password: String) async throws {
        do {
            try await client.auth.signIn(email: email, password: password)
        } catch where Self.needsConfirmation(error) {
            throw AuthModel.SignInError.emailNotConfirmed
        }
    }

    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthModel.SignUpResult {
        Self.result(of: try await client.auth.signUp(email: email, password: password, redirectTo: redirectTo))
    }

    func resendConfirmation(to email: String, redirectTo: URL) async throws {
        try await client.auth.resend(email: email, type: .signup, emailRedirectTo: redirectTo)
    }

    func session(from url: URL) async throws {
        try await client.auth.session(from: url)
    }

    func signOut() async throws {
        try await client.auth.signOut(scope: .local)
    }

    func deleteAccount() async throws {
        try await client.rpc("delete_account").execute()
        // The user is gone, so the server may refuse the sign-out call; the
        // saved session is removed from the device either way.
        try? await client.auth.signOut(scope: .local)
    }

    /// True when sign-in failed only because the account's email isn't confirmed yet.
    nonisolated static func needsConfirmation(_ error: any Error) -> Bool {
        (error as? AuthError)?.errorCode == .emailNotConfirmed
    }

    /// To avoid revealing which emails are registered, Supabase answers a sign-up
    /// for a confirmed address with a placeholder user that has no identities,
    /// rather than an error.
    nonisolated static func result(of response: AuthResponse) -> AuthModel.SignUpResult {
        if response.session != nil { return .signedIn }
        return response.user.identities?.isEmpty == true ? .alreadyRegistered : .confirmationSent
    }
}
