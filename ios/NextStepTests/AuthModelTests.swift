import Auth
import Foundation
import Testing
@testable import NextStep

/// Recognising a sign-in that failed only because the email isn't confirmed.
struct AuthModelTests {
    private func apiError(_ code: ErrorCode) -> AuthError {
        let url = URL(string: "https://example.supabase.co/auth/v1/token")!
        return .api(message: "error", errorCode: code, underlyingData: Data(),
                    underlyingResponse: HTTPURLResponse(url: url, statusCode: 400,
                                                        httpVersion: nil, headerFields: nil)!)
    }

    @Test func unconfirmedEmailNeedsConfirmation() {
        #expect(SupabaseAuthClient.needsConfirmation(apiError(.emailNotConfirmed)))
    }

    @Test func otherErrorsDoNot() {
        #expect(!SupabaseAuthClient.needsConfirmation(apiError(.invalidCredentials)))
        #expect(!SupabaseAuthClient.needsConfirmation(URLError(.notConnectedToInternet)))
    }
}

/// Recognising the confirmation link's redirect back into the app.
struct AuthCallbackTests {
    @Test func recognisesTheCallback() {
        #expect(AuthModel.isAuthCallback(URL(string: "nextstep://auth-callback?code=abc")!))
        #expect(!AuthModel.isAuthCallback(URL(string: "nextstep://other")!))
        #expect(!AuthModel.isAuthCallback(URL(string: "https://example.com/auth-callback")!))
    }

    @Test func readsTheRedirectError() {
        let fragment = URL(string: "nextstep://auth-callback#error=access_denied&error_description=Email+link+is+invalid+or+has+expired")!
        #expect(AuthModel.redirectError(in: fragment) == "Email link is invalid or has expired")
        let query = URL(string: "nextstep://auth-callback?error_description=Expired%20link")!
        #expect(AuthModel.redirectError(in: query) == "Expired link")
        #expect(AuthModel.redirectError(in: URL(string: "nextstep://auth-callback?code=abc")!) == nil)
    }
}

/// Telling a new sign-up apart from one for an already-confirmed email.
struct SignUpResultTests {
    private func user(identities: [UserIdentity]?) -> User {
        User(id: UUID(), appMetadata: [:], userMetadata: [:], aud: "authenticated",
             createdAt: .now, updatedAt: .now, identities: identities)
    }

    private func emailIdentity(for id: UUID) -> UserIdentity {
        UserIdentity(id: id.uuidString, identityId: UUID(), userId: id, identityData: [:],
                     provider: "email", createdAt: .now, lastSignInAt: nil, updatedAt: .now)
    }

    @Test func newAccountGetsAConfirmationEmail() {
        let id = UUID()
        #expect(SupabaseAuthClient.result(of: .user(user(identities: [emailIdentity(for: id)]))) == .confirmationSent)
    }

    @Test func confirmedEmailIsAlreadyRegistered() {
        #expect(SupabaseAuthClient.result(of: .user(user(identities: []))) == .alreadyRegistered)
    }
}

/// `AuthModel` against a fake client: what each call does to the app's state.
@MainActor
struct AuthModelBehaviorTests {
    private let client = MockAuthClient()
    private var model: AuthModel { AuthModel(client: client) }

    @Test func followsTheSession() async {
        let model = model
        client.sessions = [AuthModel.Session(email: "a@example.com"), nil]
        await model.observe()
        #expect(model.state == .signedOut)

        client.sessions = [AuthModel.Session(email: "a@example.com")]
        await model.observe()
        #expect(model.state == .signedIn(email: "a@example.com"))
    }

    @Test func startsLoadingUntilTheFirstSession() {
        #expect(model.state == .loading)
    }

    @Test func signInPassesTheUnconfirmedError() async {
        client.signInError = AuthModel.SignInError.emailNotConfirmed
        await #expect(throws: AuthModel.SignInError.emailNotConfirmed) {
            try await model.signIn(email: "a@example.com", password: "pw")
        }
        #expect(client.calls == ["signIn a@example.com"])
    }

    @Test func signUpAsksForTheCallbackRedirect() async throws {
        client.signUpResult = .alreadyRegistered
        let result = try await model.signUp(email: "a@example.com", password: "pw")
        #expect(result == .alreadyRegistered)
        #expect(client.redirects == [AuthModel.authCallbackURL])
    }

    @Test func resendUsesTheCallbackRedirect() async throws {
        try await model.resendConfirmation(to: "a@example.com")
        #expect(client.calls == ["resend a@example.com"])
        #expect(client.redirects == [AuthModel.authCallbackURL])
    }

    @Test func otherLinksAreIgnored() async {
        let model = model
        await model.handle(URL(string: "nextstep://other?code=abc")!)
        #expect(client.calls.isEmpty)
        #expect(model.notice == nil)
    }

    @Test func aWorkingConfirmationLinkSignsInQuietly() async {
        let model = model
        await model.handle(URL(string: "nextstep://auth-callback?code=abc")!)
        #expect(client.calls == ["session nextstep://auth-callback?code=abc"])
        #expect(model.notice == nil)
    }

    @Test func aSpentConfirmationLinkAsksToSignIn() async {
        let model = model
        client.sessionError = TestError()
        await model.handle(URL(string: "nextstep://auth-callback?code=abc")!)
        #expect(model.notice == "Your email is confirmed. Sign in to continue.")

        model.clearNotice()
        #expect(model.notice == nil)
    }

    @Test func anExpiredLinkShowsTheServersReason() async {
        let model = model
        client.sessionError = TestError()
        await model.handle(URL(string: "nextstep://auth-callback#error_description=Email+link+has+expired")!)
        #expect(model.notice == "Email link has expired")
    }

    @Test func signOutReachesTheClient() async throws {
        try await model.signOut()
        #expect(client.calls == ["signOut"])
    }

    @Test func deleteAccountReachesTheClient() async throws {
        try await model.deleteAccount()
        #expect(client.calls == ["deleteAccount"])
    }

    @Test func aFailedDeletionIsReported() async {
        client.deleteAccountError = TestError()
        await #expect(throws: TestError.self) { try await model.deleteAccount() }
    }
}
