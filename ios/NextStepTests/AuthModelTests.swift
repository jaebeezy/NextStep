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
        #expect(AuthModel.needsConfirmation(apiError(.emailNotConfirmed)))
    }

    @Test func otherErrorsDoNot() {
        #expect(!AuthModel.needsConfirmation(apiError(.invalidCredentials)))
        #expect(!AuthModel.needsConfirmation(URLError(.notConnectedToInternet)))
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
        #expect(AuthModel.result(of: .user(user(identities: [emailIdentity(for: id)]))) == .confirmationSent)
    }

    @Test func confirmedEmailIsAlreadyRegistered() {
        #expect(AuthModel.result(of: .user(user(identities: []))) == .alreadyRegistered)
    }
}
