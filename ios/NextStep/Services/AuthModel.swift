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

    func signIn(email: String, password: String) async throws {
        try await supabase.auth.signIn(email: email, password: password)
    }

    /// Returns true when the account still needs its email confirmed.
    func signUp(email: String, password: String) async throws -> Bool {
        let response = try await supabase.auth.signUp(email: email, password: password)
        return response.session == nil
    }

    func signOut() async throws {
        try await supabase.auth.signOut()
    }
}
