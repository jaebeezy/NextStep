import Foundation
import Observation
import Supabase

/// Tracks whether someone is signed in, following Supabase's auth events
/// (including the session saved from a previous launch).
@Observable
final class AuthModel {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(email: String?)
    }

    private(set) var state: State = .loading

    func observe() async {
        for await (_, session) in supabase.auth.authStateChanges {
            state = session.map { .signedIn(email: $0.user.email) } ?? .signedOut
        }
    }

    /// Fails with `email_not_confirmed` (see `needsConfirmation`) until the
    /// user has clicked the confirmation link Supabase emailed at sign-up.
    func signIn(email: String, password: String) async throws {
        try await supabase.auth.signIn(email: email, password: password)
    }

    /// Creates the account. Returns true when Supabase emailed a confirmation
    /// link and the account can't sign in until it's clicked.
    func signUp(email: String, password: String) async throws -> Bool {
        let response = try await supabase.auth.signUp(email: email, password: password)
        return response.session == nil
    }

    /// Sends the sign-up confirmation email again.
    func resendConfirmation(to email: String) async throws {
        try await supabase.auth.resend(email: email, type: .signup)
    }

    /// Signs out on this device only; other devices stay signed in.
    func signOut() async throws {
        try await supabase.auth.signOut(scope: .local)
    }

    /// True when sign-in failed only because the account's email isn't confirmed yet.
    nonisolated static func needsConfirmation(_ error: any Error) -> Bool {
        (error as? AuthError)?.errorCode == .emailNotConfirmed
    }
}
