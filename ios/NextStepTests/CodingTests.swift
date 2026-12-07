import Foundation
import PostgREST
import Testing
@testable import NextStep

/// The app's models against the JSON Supabase actually sends and expects,
/// using the same coders the Supabase client uses.
struct CodingTests {
    private let decoder = PostgrestClient.Configuration.jsonDecoder
    private let encoder = PostgrestClient.Configuration.jsonEncoder

    @Test func decodesAnOverviewRow() throws {
        let json = """
        [{
          "id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f",
          "user_id": "00000000-0000-0000-0000-00000000000a",
          "company_id": "11111111-1111-1111-1111-111111111111",
          "company_name": "Acme",
          "role_title": "iOS Engineer",
          "level": null,
          "source": "company_site",
          "resume_id": null,
          "status": "applied",
          "display_status": "ghosted",
          "applied_at": "2026-11-01T17:00:00+00:00",
          "first_response_at": null,
          "first_positive_at": null,
          "days_to_response": null,
          "got_response": false,
          "got_positive_response": false,
          "reached_interview": false,
          "reached_offer": false,
          "last_event_at": "2026-11-01T17:00:00.123456+00:00",
          "is_mature": true,
          "location": "Remote",
          "work_mode": "remote",
          "salary_min": 150000,
          "salary_max": null,
          "salary_currency": "USD",
          "salary_period": "year",
          "job_url": null,
          "notes": null,
          "created_at": "2026-11-01T17:00:05.5+00:00"
        }]
        """
        let rows = try decoder.decode([ApplicationSummary].self, from: Data(json.utf8))
        let app = try #require(rows.first)
        #expect(app.companyName == "Acme")
        #expect(app.status == .applied)
        #expect(app.displayStatus == .ghosted)
        #expect(app.source == .companySite)
        #expect(app.workMode == .remote)
        #expect(app.salaryMin == 150_000)
        #expect(app.salaryMax == nil)
        #expect(app.appliedAt == date("2026-11-01").addingTimeInterval(5 * 3600))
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

    @Test func decodesTimelineEvents() throws {
        let json = """
        [{"id": "8b0f3a2e-4c1d-4f6a-9e2b-1a2b3c4d5e6f", "kind": "round_scheduled",
          "occurred_at": "2026-12-07T19:09:00+00:00", "note": null}]
        """
        let events = try decoder.decode([TimelineEvent].self, from: Data(json.utf8))
        #expect(events.first?.kind == .roundScheduled)
    }

    /// Every argument name must match `log_application`'s parameters, and
    /// blank optionals must be left out so the database defaults apply.
    @Test func logApplicationParamsMatchTheDatabaseFunction() throws {
        let params = LogApplicationParams(
            id: UUID(), companyName: "Acme", roleTitle: "iOS Engineer",
            appliedAt: date("2026-12-07"), level: nil, location: nil, workMode: .hybrid,
            salaryMin: 150_000, salaryMax: nil, salaryCurrency: "USD", salaryPeriod: .year,
            jobUrl: nil, source: .referral, notes: nil)

        let data = try encoder.encode(params)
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
