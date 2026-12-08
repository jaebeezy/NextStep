import Foundation

/// The port the cached repository uses to reach the server. Rows come back
/// in the server's shape (`ApplicationSyncRow`, `EventSyncRow`); writes go to the
/// database functions that hold the business rules.
/// `SupabaseApplicationRemote` is the real implementation.
protocol ApplicationRemote: AnyObject {
    /// The signed-in user, or nil. Cached data belongs to exactly one user.
    var currentUserID: UUID? { get }

    /// Rows of `application_sync` changed at or after `since` (all when nil),
    /// deleted ones included, ordered by `syncUpdatedAt` then id.
    func applications(changedSince since: Date?, offset: Int, limit: Int) async throws -> [ApplicationSyncRow]
    /// Rows of `event` changed at or after `since`, deleted ones included,
    /// ordered by `updatedAt` then id.
    func events(changedSince since: Date?, offset: Int, limit: Int) async throws -> [EventSyncRow]
    func dashboardStats() async throws -> DashboardStats?
    func funnel() async throws -> [FunnelLink]

    func logApplication(_ input: ApplicationInput) async throws
    func updateApplication(_ input: ApplicationInput) async throws
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws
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

    enum CodingKeys: String, CodingKey {
        case id, kind, note
        case applicationId = "application_id"
        case occurredAt = "occurred_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}
