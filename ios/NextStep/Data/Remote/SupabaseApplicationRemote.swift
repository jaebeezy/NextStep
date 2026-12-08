import Foundation
import Supabase

/// `ApplicationRemote` over Supabase: PostgREST reads and the database's
/// write functions. The only data-layer file that imports Supabase; row-level
/// security scopes every query to the signed-in user.
final class SupabaseApplicationRemote: ApplicationRemote {
    private let client: SupabaseClient

    init(client: SupabaseClient = supabase) {
        self.client = client
    }

    var currentUserID: UUID? { client.auth.currentUser?.id }

    func applications(changedSince since: Date?, offset: Int, limit: Int) async throws -> [ApplicationSyncRow] {
        var query = client.from("application_sync").select()
        if let since { query = query.gte("sync_updated_at", value: since) }
        return try await query
            .order("sync_updated_at")
            .order("id")
            .range(from: offset, to: offset + limit - 1)
            .execute()
            .value
    }

    func events(changedSince since: Date?, offset: Int, limit: Int) async throws -> [EventSyncRow] {
        var query = client.from("event")
            .select("id, application_id, kind, occurred_at, note, updated_at, deleted_at")
        if let since { query = query.gte("updated_at", value: since) }
        return try await query
            .order("updated_at")
            .order("id")
            .range(from: offset, to: offset + limit - 1)
            .execute()
            .value
    }

    func dashboardStats() async throws -> DashboardStats? {
        let rows: [DashboardStats] = try await client.from("dashboard_stats").select().execute().value
        return rows.first
    }

    func funnel() async throws -> [FunnelLink] {
        try await client.from("funnel_links").select().execute().value
    }

    /// Creates the company (if new), the application and its "applied" event
    /// in one database transaction.
    func logApplication(_ input: ApplicationInput) async throws {
        try await client.rpc("log_application", params: ApplicationParams(input)).execute()
    }

    /// Replaces an application's details, company and applied date in one
    /// database transaction. Fields left nil are cleared.
    func updateApplication(_ input: ApplicationInput) async throws {
        try await client.rpc("update_application", params: ApplicationParams(input)).execute()
    }

    /// Adds a step to the timeline; the database recomputes the status.
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {
        try await client.from("event")
            .insert(NewEvent(applicationId: applicationID, kind: kind, actor: kind.actor,
                             occurredAt: date, roundId: nil))
            .execute()
    }

    /// Creates the next interview round and its "round_scheduled" event.
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        let existing: [RoundID] = try await client.from("round")
            .select("id")
            .eq("application_id", value: applicationID)
            .is("deleted_at", value: nil)
            .execute()
            .value
        let round: RoundID = try await client.from("round")
            .insert(NewRound(applicationId: applicationID, sequence: existing.count + 1,
                             type: type, scheduledAt: date))
            .select("id")
            .single()
            .execute()
            .value
        try await client.from("event")
            .insert(NewEvent(applicationId: applicationID, kind: .roundScheduled, actor: "company",
                             occurredAt: date, roundId: round.id))
            .execute()
    }
}

// MARK: - Wire formats

/// Arguments of the `log_application` and `update_application` database
/// functions, which share their parameter names. Nil values are left out of
/// the JSON, so the function's own defaults apply (null for every optional
/// field, which is how an edit clears one).
nonisolated struct ApplicationParams: Encodable, Sendable {
    let input: ApplicationInput

    init(_ input: ApplicationInput) { self.input = input }

    enum CodingKeys: String, CodingKey {
        case id = "p_id"
        case companyName = "p_company_name"
        case roleTitle = "p_role_title"
        case appliedAt = "p_applied_at"
        case level = "p_level"
        case location = "p_location"
        case workMode = "p_work_mode"
        case salaryMin = "p_salary_min"
        case salaryMax = "p_salary_max"
        case salaryCurrency = "p_salary_currency"
        case salaryPeriod = "p_salary_period"
        case jobUrl = "p_job_url"
        case source = "p_source"
        case notes = "p_notes"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(input.id, forKey: .id)
        try c.encode(input.companyName, forKey: .companyName)
        try c.encode(input.roleTitle, forKey: .roleTitle)
        try c.encode(input.appliedAt, forKey: .appliedAt)
        try c.encodeIfPresent(input.level, forKey: .level)
        try c.encodeIfPresent(input.location, forKey: .location)
        try c.encodeIfPresent(input.workMode, forKey: .workMode)
        try c.encodeIfPresent(input.salaryMin, forKey: .salaryMin)
        try c.encodeIfPresent(input.salaryMax, forKey: .salaryMax)
        try c.encode(input.salaryCurrency, forKey: .salaryCurrency)
        try c.encode(input.salaryPeriod, forKey: .salaryPeriod)
        try c.encodeIfPresent(input.jobUrl, forKey: .jobUrl)
        try c.encodeIfPresent(input.source, forKey: .source)
        try c.encodeIfPresent(input.notes, forKey: .notes)
    }
}

nonisolated struct NewEvent: Encodable, Sendable {
    let applicationId: UUID
    let kind: EventKind
    let actor: String
    let occurredAt: Date
    let roundId: UUID?

    enum CodingKeys: String, CodingKey {
        case kind, actor
        case applicationId = "application_id"
        case occurredAt = "occurred_at"
        case roundId = "round_id"
    }
}

nonisolated struct NewRound: Encodable, Sendable {
    let applicationId: UUID
    let sequence: Int
    let type: RoundType
    let scheduledAt: Date

    enum CodingKeys: String, CodingKey {
        case sequence, type
        case applicationId = "application_id"
        case scheduledAt = "scheduled_at"
    }
}

nonisolated struct RoundID: Decodable, Sendable {
    let id: UUID
}
