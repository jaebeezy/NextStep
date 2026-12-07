import Foundation

/// One row of the `application_overview` view: an application plus its
/// derived timing and status. This is what the list and detail screens show.
nonisolated struct ApplicationSummary: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let companyName: String
    let roleTitle: String
    let level: String?
    let source: JobSource?
    let status: ApplicationStatus
    /// Same as `status`, except old silent applications read as `.ghosted`.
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

    enum CodingKeys: String, CodingKey {
        case id, level, source, status, location, notes
        case companyName = "company_name"
        case roleTitle = "role_title"
        case displayStatus = "display_status"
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
    }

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
nonisolated struct DashboardStats: Decodable, Sendable {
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
nonisolated struct FunnelLink: Decodable, Hashable, Sendable {
    let source: String
    let target: String
    let value: Int
}

/// One row of the `event` table: a step on an application's timeline.
nonisolated struct TimelineEvent: Decodable, Identifiable, Sendable {
    let id: UUID
    let kind: EventKind
    let occurredAt: Date
    let note: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, note
        case occurredAt = "occurred_at"
    }
}

// MARK: - Writes

/// Arguments of the `log_application` and `update_application` database
/// functions, which share their parameter names. Nil values are left out of
/// the JSON, so the function's own defaults apply (null for every optional
/// field, which is how an edit clears one).
nonisolated struct LogApplicationParams: Encodable, Sendable {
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
