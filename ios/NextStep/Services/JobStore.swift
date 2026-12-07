import Foundation
import Observation
import Supabase

/// The app's data: loads the signed-in user's applications and analytics
/// from Supabase, and writes new applications and timeline events.
/// Row-level security scopes every query to the current user.
@Observable
final class JobStore {
    private(set) var applications: [ApplicationSummary] = []
    private(set) var stats: DashboardStats?
    private(set) var funnel: [FunnelLink] = []
    private(set) var hasLoaded = false
    var errorMessage: String?

    func refresh() async {
        do {
            applications = try await supabase
                .from("application_overview")
                .select()
                .order("applied_at", ascending: false, nullsFirst: false)
                .execute()
                .value
            let statRows: [DashboardStats] = try await supabase
                .from("dashboard_stats")
                .select()
                .execute()
                .value
            stats = statRows.first
            funnel = try await supabase
                .from("funnel_links")
                .select()
                .execute()
                .value
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        hasLoaded = true
    }

    /// Creates the company (if new), the application and its "applied" event
    /// in one database transaction.
    func logApplication(_ params: LogApplicationParams) async throws {
        try await supabase.rpc("log_application", params: params).execute()
        await refresh()
    }

    /// Replaces an application's details, company and applied date in one
    /// database transaction. Fields left nil are cleared.
    func updateApplication(_ params: LogApplicationParams) async throws {
        try await supabase.rpc("update_application", params: params).execute()
        await refresh()
    }

    func events(for applicationID: UUID) async throws -> [TimelineEvent] {
        try await supabase
            .from("event")
            .select("id, kind, occurred_at, note")
            .eq("application_id", value: applicationID)
            .is("deleted_at", value: nil)
            .order("occurred_at")
            .execute()
            .value
    }

    /// Adds a step to the timeline; the database recomputes the status.
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date = .now) async throws {
        try await supabase
            .from("event")
            .insert(NewEvent(applicationId: applicationID, kind: kind, actor: kind.actor,
                             occurredAt: date, roundId: nil))
            .execute()
        await refresh()
    }

    /// Creates the next interview round and its "round_scheduled" event.
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        let existing: [RoundID] = try await supabase
            .from("round")
            .select("id")
            .eq("application_id", value: applicationID)
            .is("deleted_at", value: nil)
            .execute()
            .value
        let round: RoundID = try await supabase
            .from("round")
            .insert(NewRound(applicationId: applicationID, sequence: existing.count + 1,
                             type: type, scheduledAt: date))
            .select("id")
            .single()
            .execute()
            .value
        try await supabase
            .from("event")
            .insert(NewEvent(applicationId: applicationID, kind: .roundScheduled, actor: "company",
                             occurredAt: date, roundId: round.id))
            .execute()
        await refresh()
    }

    func reset() {
        applications = []
        stats = nil
        funnel = []
        hasLoaded = false
    }
}
