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

    /// A one-off message for the sign-in screen, such as the result of opening
    /// a confirmation link that couldn't sign the user in by itself.
    private(set) var notice: String?

    /// Where Supabase sends the user after they click the confirmation link.
    /// Must be listed under Authentication → URL Configuration → Redirect URLs.
    nonisolated static let authCallbackURL = URL(string: "nextstep://auth-callback")!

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

    nonisolated enum SignUpResult: Equatable {
        /// Signed straight in (email confirmation is off in Supabase).
        case signedIn
        /// A new or still-unconfirmed account; Supabase emailed a confirmation link.
        case confirmationSent
        /// The address already belongs to a confirmed account. No email was sent.
        case alreadyRegistered
    }

    /// Creates the account.
    func signUp(email: String, password: String) async throws -> SignUpResult {
        let response = try await supabase.auth.signUp(email: email, password: password,
                                                     redirectTo: Self.authCallbackURL)
        return Self.result(of: response)
    }

    /// To avoid revealing which emails are registered, Supabase answers a sign-up
    /// for a confirmed address with a placeholder user that has no identities,
    /// rather than an error.
    nonisolated static func result(of response: AuthResponse) -> SignUpResult {
        if response.session != nil { return .signedIn }
        return response.user.identities?.isEmpty == true ? .alreadyRegistered : .confirmationSent
    }

    /// Sends the sign-up confirmation email again.
    func resendConfirmation(to email: String) async throws {
        try await supabase.auth.resend(email: email, type: .signup,
                                       emailRedirectTo: Self.authCallbackURL)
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
            try await supabase.auth.session(from: url)
        } catch {
            notice = Self.redirectError(in: url) ?? "Your email is confirmed. Sign in to continue."
        }
    }

    func clearNotice() { notice = nil }

    /// Signs out on this device only; other devices stay signed in.
    func signOut() async throws {
        try await supabase.auth.signOut(scope: .local)
    }

    /// True when sign-in failed only because the account's email isn't confirmed yet.
    nonisolated static func needsConfirmation(_ error: any Error) -> Bool {
        (error as? AuthError)?.errorCode == .emailNotConfirmed
    }

    nonisolated static func isAuthCallback(_ url: URL) -> Bool {
        url.scheme == authCallbackURL.scheme && url.host() == authCallbackURL.host()
    }

    /// The `error_description` Supabase adds to the redirect (query or fragment)
    /// when the link was invalid, e.g. "Email link is invalid or has expired".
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
