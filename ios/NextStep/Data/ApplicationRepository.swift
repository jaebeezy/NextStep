import Foundation

/// Everything the screens show, as plain domain values.
nonisolated struct ApplicationSnapshot: Equatable, Sendable {
    var applications: [ApplicationSummary] = []
    var stats: DashboardStats?
    var funnel: [FunnelLink] = []
    /// Each application's timeline, oldest first.
    var events: [UUID: [TimelineEvent]] = [:]
    /// When the data last came from the server; nil if it never has.
    var lastSyncedAt: Date?

    static let empty = ApplicationSnapshot()
}

/// The port the app's state (`JobStore`) depends on. It speaks only in
/// domain types, so nothing above it knows about Supabase, SwiftData or the
/// network. `CachedApplicationRepository` is the real implementation; tests
/// and previews can pass any other.
protocol ApplicationRepository: AnyObject {
    /// What is stored on the device, instantly and without the network.
    func cached() throws -> ApplicationSnapshot
    /// Brings the device up to date with the server, then returns `cached()`.
    func sync() async throws -> ApplicationSnapshot

    /// Writes go to the server, which applies the business rules; call
    /// `sync()` afterwards to see the result.
    func logApplication(_ input: ApplicationInput) async throws
    func updateApplication(_ input: ApplicationInput) async throws
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws
    /// Moves a step to another date; an interview's round moves with it and,
    /// when `roundType` is given, takes that type.
    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws
    /// Removes a step (soft delete, so it syncs); an interview's round goes with it.
    func deleteEvent(_ eventID: UUID) async throws
    /// Removes an application and its timeline (soft delete, so it syncs).
    func deleteApplication(_ applicationID: UUID) async throws

    /// Deletes everything stored on the device (on sign-out).
    func clear() throws
}
