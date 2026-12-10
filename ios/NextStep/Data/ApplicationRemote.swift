import Foundation

/// The port the cached repository uses to reach the server. Rows come back
/// in the server's shape (`ApplicationSyncRow`, `EventSyncRow`); writes go to the
/// database functions that hold the business rules.
/// `SupabaseApplicationRemote` is the real implementation.
protocol ApplicationRemote: AnyObject, Sendable {
    /// The signed-in user, or nil. Cached data belongs to exactly one user.
    var currentUserID: UUID? { get }

    /// Rows of `application_sync` changed at or after `since` (all when nil),
    /// deleted ones included, ordered by `syncUpdatedAt` then id.
    func applications(changedSince since: Date?, offset: Int, limit: Int) async throws -> [ApplicationSyncRow]
    /// Rows of `event` changed at or after `since`, deleted ones included,
    /// ordered by `updatedAt` then id. An interview's row carries its round's type.
    func events(changedSince since: Date?, offset: Int, limit: Int) async throws -> [EventSyncRow]
    func dashboardStats() async throws -> DashboardStats?
    func funnel() async throws -> [FunnelLink]

    func logApplication(_ input: ApplicationInput) async throws
    func updateApplication(_ input: ApplicationInput) async throws
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws
    /// Moves a step to another date; an interview's round moves with it and,
    /// when `roundType` is given, takes that type.
    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws
    /// Removes a step (soft delete, so it syncs); an interview's round goes with it.
    func deleteEvent(_ eventID: UUID) async throws
    /// Removes an application (soft delete, so it syncs). Its timeline leaves
    /// the device with it.
    func deleteApplication(_ applicationID: UUID) async throws
}

/// One row of the `application_sync` view, as the server sends it.
nonisolated struct ApplicationSyncRow: Decodable, Equatable, Sendable {
    let id: UUID
    let companyName: String?
    let roleTitle: String
    let level: String?
    let source: JobSource?
    let status: ApplicationStatus
    let appliedAt: Date?
    let firstResponseAt: Date?
    let daysToResponse: Double?
    let lastEventAt: Date?
    let location: String?
    let workMode: WorkMode?
    let salaryMin: Int?
    let salaryMax: Int?
    let salaryCurrency: String
    let salaryPeriod: SalaryPeriod
    let jobUrl: String?
    let notes: String?
    let createdAt: Date
    let ghostAfterDays: Int
    let deletedAt: Date?
    /// The change cursor: the latest change to anything this row is built from.
    let syncUpdatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, level, source, status, location, notes
        case companyName = "company_name"
        case roleTitle = "role_title"
        case appliedAt = "applied_at"
        case firstResponseAt = "first_response_at"
        case daysToResponse = "days_to_response"
        case lastEventAt = "last_event_at"
        case workMode = "work_mode"
        case salaryMin = "salary_min"
        case salaryMax = "salary_max"
        case salaryCurrency = "salary_currency"
        case salaryPeriod = "salary_period"
        case jobUrl = "job_url"
        case createdAt = "created_at"
        case ghostAfterDays = "ghost_after_days"
        case deletedAt = "deleted_at"
        case syncUpdatedAt = "sync_updated_at"
    }
}

/// One row of the `event` table, as the server sends it.
nonisolated struct EventSyncRow: Decodable, Equatable, Sendable {
    let id: UUID
    let applicationId: UUID
    let kind: EventKind
    let occurredAt: Date
    let note: String?
    let updatedAt: Date
    let deletedAt: Date?
    /// An interview's round type, embedded from `round` as `{"type": ...}`.
    var roundType: RoundType? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, note, round
        case applicationId = "application_id"
        case occurredAt = "occurred_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    private struct EmbeddedRound: Decodable {
        let type: String
    }
}

nonisolated extension EventSyncRow {
    /// In an extension so the memberwise init stays available.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        applicationId = try c.decode(UUID.self, forKey: .applicationId)
        kind = try c.decode(EventKind.self, forKey: .kind)
        occurredAt = try c.decode(Date.self, forKey: .occurredAt)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        // A type this app doesn't know yet shows as no type, not a failed sync.
        roundType = try c.decodeIfPresent(EmbeddedRound.self, forKey: .round)
            .flatMap { RoundType(rawValue: $0.type) }
    }
}
