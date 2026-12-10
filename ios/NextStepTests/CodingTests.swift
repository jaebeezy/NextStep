import Foundation
import PostgREST
import Testing
@testable import NextStep

/// The app's models against the JSON Supabase actually sends and expects,
/// using the same coders the Supabase client uses.
struct CodingTests {
    private let decoder = PostgrestClient.Configuration.jsonDecoder
    private let encoder = PostgrestClient.Configuration.jsonEncoder

    @Test func decodesASyncRow() throws {
        let json = """
        [{
          "id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "user_id": "00000000-0000-0000-0000-00000000000a",
          "company_name": "Acme",
          "role_title": "iOS Engineer",
          "level": null,
          "source": "company_site",
          "status": "applied",
          "applied_at": "2026-11-01T17:00:00+00:00",
          "first_response_at": null,
          "days_to_response": null,
          "last_event_at": "2026-11-01T17:00:00.123456+00:00",
          "location": "Remote",
          "work_mode": "remote",
          "salary_min": 150000,
          "salary_max": null,
          "salary_currency": "USD",
          "salary_period": "year",
          "job_url": null,
          "notes": null,
          "created_at": "2026-11-01T17:00:05.5+00:00",
          "ghost_after_days": 21,
          "deleted_at": null,
          "sync_updated_at": "2026-12-08T09:15:42.987654+00:00"
        }]
        """
        let rows = try decoder.decode([ApplicationSyncRow].self, from: Data(json.utf8))
        let row = try #require(rows.first)
        #expect(row.companyName == "Acme")
        #expect(row.status == .applied)
        #expect(row.source == .companySite)
        #expect(row.workMode == .remote)
        #expect(row.salaryMin == 150_000)
        #expect(row.salaryMax == nil)
        #expect(row.ghostAfterDays == 21)
        #expect(row.deletedAt == nil)
        #expect(row.appliedAt == date("2026-11-01").addingTimeInterval(5 * 3600))
        #expect(row.syncUpdatedAt > date("2026-12-07"))
    }

    @Test func decodesASoftDeletedSyncRow() throws {
        let json = """
        {"id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f", "company_name": null, "role_title": "x",
         "level": null, "source": null, "status": "applied", "applied_at": null,
         "first_response_at": null, "days_to_response": null, "last_event_at": null,
         "location": null, "work_mode": null, "salary_min": null, "salary_max": null,
         "salary_currency": "USD", "salary_period": "year", "job_url": null, "notes": null,
         "created_at": "2026-11-01T17:00:00+00:00", "ghost_after_days": 21,
         "deleted_at": "2026-12-08T09:00:00+00:00", "sync_updated_at": "2026-12-08T09:00:00+00:00"}
        """
        let row = try decoder.decode(ApplicationSyncRow.self, from: Data(json.utf8))
        #expect(row.deletedAt != nil)
        #expect(row.companyName == nil)
    }

    @Test func decodesDashboardStatsWithMissingRates() throws {
        let json = """
        {"user_id": "00000000-0000-0000-0000-00000000000a",
         "total_applied": 4, "active_pipeline": 3,
         "response_rate": null, "positive_response_rate": null,
         "median_days_to_response": 0.0,
         "interview_rate": 0.25, "offer_rate": 0.25, "ghosted": 0}
        """
        let stats = try decoder.decode(DashboardStats.self, from: Data(json.utf8))
        #expect(stats.totalApplied == 4)
        #expect(stats.responseRate == nil)
        #expect(stats.interviewRate == 0.25)
    }

    @Test func decodesEventSyncRows() throws {
        let json = """
        [{"id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "application_id": "11111111-1111-1111-1111-111111111111", "kind": "round_scheduled",
          "occurred_at": "2026-12-07T19:09:00+00:00", "note": null,
          "updated_at": "2026-12-07T19:09:01.5+00:00", "deleted_at": null}]
        """
        let events = try decoder.decode([EventSyncRow].self, from: Data(json.utf8))
        #expect(events.first?.kind == .roundScheduled)
        #expect(events.first?.deletedAt == nil)
    }

    /// The event query embeds `round:round_id(type)`.
    @Test func decodesAnInterviewsRoundType() throws {
        let json = """
        [{"id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "application_id": "11111111-1111-1111-1111-111111111111", "kind": "round_scheduled",
          "occurred_at": "2026-12-07T19:09:00+00:00", "note": null,
          "updated_at": "2026-12-07T19:09:01.5+00:00", "deleted_at": null,
          "round": {"type": "system_design"}},
         {"id": "9b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "application_id": "11111111-1111-1111-1111-111111111111", "kind": "round_scheduled",
          "occurred_at": "2026-12-08T19:09:00+00:00", "note": null,
          "updated_at": "2026-12-08T19:09:01.5+00:00", "deleted_at": null,
          "round": {"type": "some_future_type"}},
         {"id": "ab0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "application_id": "11111111-1111-1111-1111-111111111111", "kind": "response",
          "occurred_at": "2026-12-06T19:09:00+00:00", "note": null,
          "updated_at": "2026-12-06T19:09:01.5+00:00", "deleted_at": null, "round": null}]
        """
        let events = try decoder.decode([EventSyncRow].self, from: Data(json.utf8))
        #expect(events.map(\.roundType) == [.systemDesign, nil, nil])
    }

    /// The names must match `update_event`'s parameters, and a missing
    /// round type is left out so the function keeps the round's type.
    @Test func updateEventParamsLeaveTheTypeOutWhenNotGiven() throws {
        let encoder = JSONEncoder()
        let moved = try JSONSerialization.jsonObject(
            with: encoder.encode(UpdateEventParams(eventId: UUID(), occurredAt: .now, roundType: nil))) as? [String: Any]
        let retyped = try JSONSerialization.jsonObject(
            with: encoder.encode(UpdateEventParams(eventId: UUID(), occurredAt: .now, roundType: .technical))) as? [String: Any]
        #expect(moved.map { Set($0.keys) } == ["p_event_id", "p_occurred_at"])
        #expect(retyped?["p_round_type"] as? String == "technical")
    }

    @Test func scheduleRoundParamsMatchTheDatabaseFunction() throws {
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(ScheduleRoundParams(applicationId: UUID(), type: .onsite, scheduledAt: .now)))
            as? [String: Any]
        #expect(json.map { Set($0.keys) } == ["p_application_id", "p_type", "p_scheduled_at"])
        #expect(json?["p_type"] as? String == "onsite")
    }

    /// Every argument name must match `log_application`'s parameters, and
    /// blank optionals must be left out so the database defaults apply.
    @Test func applicationParamsMatchTheDatabaseFunction() throws {
        let input = ApplicationInput(
            id: UUID(), companyName: "Acme", roleTitle: "iOS Engineer",
            appliedAt: date("2026-12-07"), level: nil, location: nil, workMode: .hybrid,
            salaryMin: 150_000, salaryMax: nil, salaryCurrency: "USD", salaryPeriod: .year,
            jobUrl: nil, source: .referral, notes: nil)

        let data = try encoder.encode(ApplicationParams(input))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == [
            "p_id", "p_company_name", "p_role_title", "p_applied_at", "p_work_mode",
            "p_salary_min", "p_salary_currency", "p_salary_period", "p_source",
        ])
        #expect(object["p_work_mode"] as? String == "hybrid")
        #expect(object["p_source"] as? String == "referral")
    }

    @Test func newEventUsesColumnNames() throws {
        let event = NewEvent(applicationId: UUID(), kind: .offerReceived, actor: EventKind.offerReceived.actor,
                             occurredAt: .now, roundId: nil)
        let object = try #require(
            try JSONSerialization.jsonObject(with: encoder.encode(event)) as? [String: Any])
        #expect(object["kind"] as? String == "offer_received")
        #expect(object["actor"] as? String == "company")
        #expect(object["application_id"] != nil)
        #expect(object["round_id"] == nil)
    }

    /// Every status the database can return must decode, or one bad row
    /// would empty the whole list.
    @Test(arguments: ["saved", "applied", "screening", "interviewing", "offer",
                      "accepted", "declined", "rejected", "withdrawn", "ghosted"])
    func everyDatabaseStatusDecodes(_ raw: String) {
        #expect(ApplicationStatus(rawValue: raw) != nil)
    }
}
