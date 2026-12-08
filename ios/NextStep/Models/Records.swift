import Foundation

/// One application as the app shows it: its details plus the timing and
/// status derived from its timeline. A plain domain value: the data layer
/// builds it from the on-device cache, which syncs from `application_sync`.
nonisolated struct ApplicationSummary: Identifiable, Hashable, Sendable {
    let id: UUID
    let companyName: String
    let roleTitle: String
    let level: String?
    let source: JobSource?
    let status: ApplicationStatus
    /// Same as `status`, except old silent applications read as `.ghosted`
    /// (see `ApplicationRules.displayStatus`).
    let displayStatus: ApplicationStatus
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

    /// "$150K–$180K /yr", or nil when no salary was given.
    var salaryText: String? {
        let style = IntegerFormatStyle<Int>.Currency(code: salaryCurrency)
            .notation(.compactName)
            .precision(.fractionLength(0...1))
        let range: String
        switch (salaryMin, salaryMax) {
        case let (min?, max?) where min == max: range = min.formatted(style)
        case let (min?, max?): range = "\(min.formatted(style))–\(max.formatted(style))"
        case let (min?, nil): range = "\(min.formatted(style))+"
        case let (nil, max?): range = "Up to \(max.formatted(style))"
        case (nil, nil): return nil
        }
        return "\(range) \(salaryPeriod.suffix)"
    }

    /// Value used to sort by salary: the top of the range (else the bottom),
    /// annualized so hourly and monthly pay compare fairly with yearly.
    var salarySortValue: Int? {
        (salaryMax ?? salaryMin).map { $0 * salaryPeriod.perYear }
    }
}

/// The single row of `dashboard_stats` for the signed-in user.
nonisolated struct DashboardStats: Codable, Equatable, Sendable {
    let totalApplied: Int
    let activePipeline: Int
    let responseRate: Double?
    let positiveResponseRate: Double?
    let medianDaysToResponse: Double?
    let interviewRate: Double?
    let offerRate: Double?
    let ghosted: Int

    enum CodingKeys: String, CodingKey {
        case ghosted
        case totalApplied = "total_applied"
        case activePipeline = "active_pipeline"
        case responseRate = "response_rate"
        case positiveResponseRate = "positive_response_rate"
        case medianDaysToResponse = "median_days_to_response"
        case interviewRate = "interview_rate"
        case offerRate = "offer_rate"
    }
}

/// One band of the Sankey diagram, from `funnel_links`.
nonisolated struct FunnelLink: Codable, Hashable, Sendable {
    let source: String
    let target: String
    let value: Int
}

/// A step on an application's timeline.
nonisolated struct TimelineEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let kind: EventKind
    let occurredAt: Date
    let note: String?
    /// For an interview: which kind of round it is.
    var roundType: RoundType? = nil
}

/// What the add and edit forms save: an application's editable details.
/// Optional fields left nil are cleared on an edit.
nonisolated struct ApplicationInput: Equatable, Sendable {
    let id: UUID
    let companyName: String
    let roleTitle: String
    let appliedAt: Date
    let level: String?
    let location: String?
    let workMode: WorkMode?
    let salaryMin: Int?
    let salaryMax: Int?
    let salaryCurrency: String
    let salaryPeriod: SalaryPeriod
    let jobUrl: String?
    let source: JobSource?
    let notes: String?
}
