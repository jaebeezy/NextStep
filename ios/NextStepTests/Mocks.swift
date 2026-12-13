import Foundation
@testable import NextStep

struct TestError: LocalizedError, Equatable {
    var message = "Offline"
    var errorDescription: String? { message }
}

/// An in-memory stand-in for the server behind `ApplicationRemote`. It holds
/// rows like the database would and answers change queries the same way
/// (`>= since`, ordered by change time then id, paged by offset and limit),
/// recording every request so tests can check what the repository asked for.
@MainActor
final class MockApplicationRemote: ApplicationRemote {
    var currentUserID: UUID? = UUID()
    var applicationRows: [ApplicationSyncRow] = []
    var eventRows: [EventSyncRow] = []
    var stats: DashboardStats?
    var funnelLinks: [FunnelLink] = []

    /// Set to make every read fail.
    var readError: Error?

    private(set) var applicationRequests: [(since: Date?, offset: Int, limit: Int)] = []
    private(set) var eventRequests: [(since: Date?, offset: Int, limit: Int)] = []
    private(set) var writes: [String] = []
    private(set) var loggedInputs: [ApplicationInput] = []

    func applications(changedSince since: Date?, offset: Int, limit: Int) async throws -> [ApplicationSyncRow] {
        applicationRequests.append((since, offset, limit))
        if let readError { throw readError }
        return page(applicationRows, since: since, offset: offset, limit: limit) { ($0.syncUpdatedAt, $0.id) }
    }

    func events(changedSince since: Date?, offset: Int, limit: Int) async throws -> [EventSyncRow] {
        eventRequests.append((since, offset, limit))
        if let readError { throw readError }
        return page(eventRows, since: since, offset: offset, limit: limit) { ($0.updatedAt, $0.id) }
    }

    func dashboardStats() async throws -> DashboardStats? {
        if let readError { throw readError }
        return stats
    }

    func funnel() async throws -> [FunnelLink] {
        if let readError { throw readError }
        return funnelLinks
    }

    func logApplication(_ input: ApplicationInput) async throws {
        writes.append("logApplication")
        loggedInputs.append(input)
    }

    func updateApplication(_ input: ApplicationInput) async throws {
        writes.append("updateApplication")
        loggedInputs.append(input)
    }

    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {
        writes.append("logEvent \(kind.rawValue)")
    }

    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        writes.append("scheduleRound")
    }

    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws {
        writes.append("updateEvent")
    }

    func deleteEvent(_ eventID: UUID) async throws {
        writes.append("deleteEvent")
    }

    func deleteApplication(_ applicationID: UUID) async throws {
        writes.append("deleteApplication")
    }

    private func page<Row>(_ rows: [Row], since: Date?, offset: Int, limit: Int,
                           key: (Row) -> (Date, UUID)) -> [Row] {
        let matching = rows
            .filter { since == nil || key($0).0 >= since! }
            .sorted { key($0).0 != key($1).0 ? key($0).0 < key($1).0 : key($0).1.uuidString < key($1).1.uuidString }
        return Array(matching.dropFirst(offset).prefix(limit))
    }
}

/// A stand-in for `ApplicationRepository`, for testing `JobStore` alone.
@MainActor
final class MockApplicationRepository: ApplicationRepository {
    var cachedSnapshot = ApplicationSnapshot.empty
    var syncResult: Result<ApplicationSnapshot, Error> = .success(.empty)
    /// Runs when `sync()` starts, before it returns.
    var onSync: () -> Void = {}

    private(set) var syncCount = 0
    private(set) var calls: [String] = []
    private(set) var inputs: [ApplicationInput] = []

    func cached() throws -> ApplicationSnapshot { cachedSnapshot }

    func sync() async throws -> ApplicationSnapshot {
        syncCount += 1
        onSync()
        return try syncResult.get()
    }

    func logApplication(_ input: ApplicationInput) async throws {
        calls.append("logApplication")
        inputs.append(input)
    }

    func updateApplication(_ input: ApplicationInput) async throws {
        calls.append("updateApplication")
        inputs.append(input)
    }

    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {
        calls.append("logEvent \(kind.rawValue)")
    }

    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        calls.append("scheduleRound")
    }

    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws {
        calls.append("updateEvent")
    }

    func deleteEvent(_ eventID: UUID) async throws {
        calls.append("deleteEvent")
    }

    func deleteApplication(_ applicationID: UUID) async throws {
        calls.append("deleteApplication")
    }

    func clear() throws {
        calls.append("clear")
    }
}

/// A stand-in for `AuthClient` that records calls and replays sessions.
@MainActor
final class MockAuthClient: AuthClient {
    /// Sent in order by `sessionChanges()`, then the stream ends.
    var sessions: [AuthModel.Session?] = []
    var signInError: Error?
    var sessionError: Error?
    var signUpResult = AuthModel.SignUpResult.confirmationSent

    private(set) var calls: [String] = []
    private(set) var redirects: [URL] = []

    func sessionChanges() -> AsyncStream<AuthModel.Session?> {
        let sessions = sessions
        return AsyncStream { continuation in
            for session in sessions { continuation.yield(session) }
            continuation.finish()
        }
    }

    func signIn(email: String, password: String) async throws {
        calls.append("signIn \(email)")
        if let signInError { throw signInError }
    }

    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthModel.SignUpResult {
        calls.append("signUp \(email)")
        redirects.append(redirectTo)
        return signUpResult
    }

    func resendConfirmation(to email: String, redirectTo: URL) async throws {
        calls.append("resend \(email)")
        redirects.append(redirectTo)
    }

    func session(from url: URL) async throws {
        calls.append("session \(url.absoluteString)")
        if let sessionError { throw sessionError }
    }

    func signOut() async throws {
        calls.append("signOut")
    }

    var deleteAccountError: Error?

    func deleteAccount() async throws {
        calls.append("deleteAccount")
        if let deleteAccountError { throw deleteAccountError }
    }
}
