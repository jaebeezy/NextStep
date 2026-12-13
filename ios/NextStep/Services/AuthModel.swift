import Foundation
import Observation

/// Tracks whether someone is signed in, following the auth client's session
/// changes (including the session saved from a previous launch).
@Observable
final class AuthModel {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(email: String?)
    }

    /// A signed-in session, as far as the app needs to know.
    nonisolated struct Session: Equatable, Sendable {
        var email: String?
    }

    nonisolated enum SignUpResult: Equatable, Sendable {
        /// Signed straight in (email confirmation is off).
        case signedIn
        /// A new or still-unconfirmed account; a confirmation link was emailed.
        case confirmationSent
        /// The address already belongs to a confirmed account. No email was sent.
        case alreadyRegistered
    }

    nonisolated enum SignInError: LocalizedError, Equatable {
        /// The account exists, but its email isn't confirmed yet.
        case emailNotConfirmed

        var errorDescription: String? { "Confirm your email first. Check your inbox for the link." }
    }

    private(set) var state: State = .loading

    /// A one-off message for the sign-in screen, such as the result of opening
    /// a confirmation link that couldn't sign the user in by itself.
    private(set) var notice: String?

    /// Where the confirmation email sends the user after they click its link.
    /// Must be listed under Authentication → URL Configuration → Redirect URLs.
    nonisolated static let authCallbackURL = URL(string: "nextstep://auth-callback")!

    @ObservationIgnored private let client: AuthClient

    init(client: AuthClient) {
        self.client = client
    }

    /// Follows the session until the app ends.
    func observe() async {
        for await session in client.sessionChanges() {
            state = session.map { .signedIn(email: $0.email) } ?? .signedOut
        }
    }

    /// Fails with `SignInError.emailNotConfirmed` until the user has clicked
    /// the confirmation link emailed at sign-up.
    func signIn(email: String, password: String) async throws {
        try await client.signIn(email: email, password: password)
    }

    /// Creates the account.
    func signUp(email: String, password: String) async throws -> SignUpResult {
        try await client.signUp(email: email, password: password, redirectTo: Self.authCallbackURL)
    }

    /// Sends the sign-up confirmation email again.
    func resendConfirmation(to email: String) async throws {
        try await client.resendConfirmation(to: email, redirectTo: Self.authCallbackURL)
    }

    /// Handles `nextstep://auth-callback?code=…`, where the confirmation link lands.
    /// The account is already confirmed by then; this exchanges the code for a
    /// session, which `observe()` turns into `.signedIn`. The exchange fails when
    /// the link was opened on another device, was already used, or expired, so
    /// the user is told to sign in instead.
    func handle(_ url: URL) async {
        guard Self.isAuthCallback(url) else { return }
        notice = nil
        do {
            try await client.session(from: url)
        } catch {
            notice = Self.redirectError(in: url) ?? "Your email is confirmed. Sign in to continue."
        }
    }

    func clearNotice() { notice = nil }

    /// Signs out on this device only; other devices stay signed in.
    func signOut() async throws {
        try await client.signOut()
    }

    /// Permanently deletes the account and all its data on the server, then
    /// signs out, which clears this device's copy too.
    func deleteAccount() async throws {
        try await client.deleteAccount()
    }

    nonisolated static func isAuthCallback(_ url: URL) -> Bool {
        url.scheme == authCallbackURL.scheme && url.host() == authCallbackURL.host()
    }

    /// The `error_description` added to the redirect (query or fragment) when
    /// the link was invalid, e.g. "Email link is invalid or has expired".
    nonisolated static func redirectError(in url: URL) -> String? {
        var items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let fragment = url.fragment() {
            var parsed = URLComponents()
            parsed.query = fragment
            items += parsed.queryItems ?? []
        }
        return items.first { $0.name == "error_description" }?.value?
            .replacingOccurrences(of: "+", with: " ")
    }
}
