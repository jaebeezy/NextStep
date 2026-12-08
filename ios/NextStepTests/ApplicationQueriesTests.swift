import Foundation
import Testing
@testable import NextStep

/// Filtering, sorting and weekly grouping behind the list and Insights.
struct ApplicationQueriesTests {
    private let acme = makeApplication(company: "Acme", role: "iOS Engineer", status: .offer,
                                       appliedAt: date("2026-12-01"),
                                       salaryMin: 150_000, salaryMax: 180_000)
    private let globex = makeApplication(company: "globex", role: "Mobile Developer", status: .rejected,
                                         appliedAt: date("2026-12-03"),
                                         salaryMin: 130_000, salaryMax: 150_000)
    private let umbrella = makeApplication(company: "Umbrella", role: "Contract Swift Developer",
                                           appliedAt: date("2026-12-05"),
                                           salaryMin: 85, period: .hour)
    private let initech = makeApplication(company: "Initech", role: "Software Engineer II",
                                          status: .applied, displayStatus: .ghosted,
                                          appliedAt: date("2026-11-01"))

    private var all: [ApplicationSummary] { [acme, globex, umbrella, initech] }

    private func names(_ apps: [ApplicationSummary]) -> [String] { apps.map(\.companyName) }

    // MARK: Sorting

    @Test func defaultIsNewestApplicationFirst() {
        #expect(names(ApplicationQueries.rows(all)) == ["Umbrella", "globex", "Acme", "Initech"])
    }

    @Test func companySortIgnoresCase() {
        let rows = ApplicationQueries.rows(all, sortKey: .company, ascending: true)
        #expect(names(rows) == ["Acme", "globex", "Initech", "Umbrella"])
    }

    @Test func statusSortFollowsThePipeline() {
        let rows = ApplicationQueries.rows(all, sortKey: .status, ascending: true)
        #expect(rows.map(\.displayStatus) == [.applied, .offer, .rejected, .ghosted])
    }

    /// $85/hr is about $177K a year, so it sits between the two yearly ranges.
    @Test func salarySortCompareAnnualPay() {
        let rows = ApplicationQueries.rows(all, sortKey: .salary, ascending: false)
        #expect(names(rows) == ["Acme", "Umbrella", "globex", "Initech"])
    }

    @Test(arguments: [true, false])
    func missingValuesGoLastInBothDirections(ascending: Bool) {
        let rows = ApplicationQueries.rows(all, sortKey: .salary, ascending: ascending)
        #expect(rows.last?.companyName == "Initech")
    }

    @Test func tiesFallBackToNewestFirst() {
        let older = makeApplication(company: "Older", appliedAt: date("2026-12-01"), salaryMin: 100)
        let newer = makeApplication(company: "Newer", appliedAt: date("2026-12-02"), salaryMin: 100)
        let rows = ApplicationQueries.rows([older, newer], sortKey: .salary, ascending: true)
        #expect(names(rows) == ["Newer", "Older"])
    }

    // MARK: Filtering

    @Test func searchMatchesCompanyOrTitleIgnoringCase() {
        #expect(names(ApplicationQueries.rows(all, search: "GLOB")) == ["globex"])
        #expect(names(ApplicationQueries.rows(all, search: " swift ")) == ["Umbrella"])
        #expect(ApplicationQueries.rows(all, search: "nothing like this").isEmpty)
    }

    /// The filter uses the status the user sees, so "Ghosted" finds Initech
    /// even though its stored status is still "applied".
    @Test func statusFilterUsesDisplayedStatus() {
        #expect(names(ApplicationQueries.rows(all, status: .ghosted)) == ["Initech"])
        #expect(names(ApplicationQueries.rows(all, status: .applied)) == ["Umbrella"])
    }

    // MARK: Weekly counts

    @Test func groupsApplicationsByCalendarWeek() {
        let apps = [
            makeApplication(appliedAt: date("2026-11-30")),  // Mon, week of Sun Nov 29
            makeApplication(appliedAt: date("2026-12-05")),  // Sat, same week
            makeApplication(appliedAt: date("2026-12-07")),  // Mon, next week
            makeApplication(appliedAt: nil),                 // saved, never applied
        ]
        let weeks = ApplicationQueries.counts(apps, per: .week, calendar: utcCalendar)
        #expect(weeks.map(\.count) == [2, 1])
        #expect(weeks.first?.start == utcCalendar.date(from: DateComponents(year: 2026, month: 11, day: 29)))
    }

    @Test func groupsApplicationsByDay() {
        let apps = [
            makeApplication(appliedAt: date("2026-12-05")),
            makeApplication(appliedAt: date("2026-12-05").addingTimeInterval(3_600)),  // same day, later
            makeApplication(appliedAt: date("2026-12-07")),                            // skips a day
            makeApplication(appliedAt: nil),
        ]
        let days = ApplicationQueries.counts(apps, per: .day, calendar: utcCalendar)
        #expect(days.map(\.count) == [2, 1])
        #expect(days.map(\.start) == [5, 7].map { utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: $0))! })
    }
}
