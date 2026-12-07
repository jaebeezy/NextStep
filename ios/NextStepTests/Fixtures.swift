import Foundation
@testable import NextStep

/// Builds an `ApplicationSummary` with sensible defaults, so each test only
/// spells out the fields it cares about.
func makeApplication(
    company: String = "Acme",
    role: String = "iOS Engineer",
    status: ApplicationStatus = .applied,
    displayStatus: ApplicationStatus? = nil,
    appliedAt: Date? = date("2026-12-01"),
    lastEventAt: Date? = nil,
    salaryMin: Int? = nil,
    salaryMax: Int? = nil,
    period: SalaryPeriod = .year,
    currency: String = "USD",
    createdAt: Date = date("2026-12-01")
) -> ApplicationSummary {
    ApplicationSummary(
        id: UUID(),
        companyName: company,
        roleTitle: role,
        level: nil,
        source: nil,
        status: status,
        displayStatus: displayStatus ?? status,
        appliedAt: appliedAt,
        firstResponseAt: nil,
        daysToResponse: nil,
        lastEventAt: lastEventAt ?? appliedAt,
        location: nil,
        workMode: nil,
        salaryMin: salaryMin,
        salaryMax: salaryMax,
        salaryCurrency: currency,
        salaryPeriod: period,
        jobUrl: nil,
        notes: nil,
        createdAt: createdAt
    )
}

/// Noon UTC on the given "yyyy-MM-dd" day.
func date(_ day: String) -> Date {
    let formatter = ISO8601DateFormatter()
    return formatter.date(from: "\(day)T12:00:00Z")!
}

/// A Gregorian calendar fixed to UTC, so week grouping doesn't depend on the
/// machine running the tests.
var utcCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 1
    return calendar
}
