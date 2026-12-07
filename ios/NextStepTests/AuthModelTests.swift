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
