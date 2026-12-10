import Foundation

/// Columns the Applications list can sort by.
nonisolated enum SortKey: String, CaseIterable, Identifiable, Sendable {
    case applied = "Date Applied"
    case lastActivity = "Last Activity"
    case company = "Company"
    case role = "Job Title"
    case status = "Status"
    case salary = "Salary"

    var id: String { rawValue }

    /// The direction that reads naturally when you first pick this column.
    var defaultAscending: Bool {
        switch self {
        case .company, .role, .status: true
        case .applied, .lastActivity, .salary: false
        }
    }
}

/// Filtering, sorting and grouping for lists of applications. Pure functions,
/// so the list and charts stay simple and the rules are unit-tested.
nonisolated enum ApplicationQueries {
    /// Applications matching the status filter and search text (company or
    /// title, case-insensitive), in the requested order.
    static func rows(
        _ apps: [ApplicationSummary],
        status: ApplicationStatus? = nil,
        search: String = "",
        sortKey: SortKey = .applied,
        ascending: Bool = false
    ) -> [ApplicationSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return apps
            .filter { app in
                (status == nil || app.displayStatus == status)
                    && (query.isEmpty
                        || app.companyName.lowercased().contains(query)
                        || app.roleTitle.lowercased().contains(query))
            }
            .sorted { areInOrder($0, $1, by: sortKey, ascending: ascending) }
    }

    /// Sort comparator. Missing values always go last, whatever the direction;
    /// ties fall back to newest application first.
    static func areInOrder(_ a: ApplicationSummary, _ b: ApplicationSummary,
                           by key: SortKey, ascending: Bool) -> Bool {
        func compare<T: Comparable>(_ x: T?, _ y: T?) -> Bool? {
            switch (x, y) {
            case let (x?, y?): x == y ? nil : (ascending ? x < y : x > y)
            case (nil, nil): nil
            case (nil, _): false
            case (_, nil): true
            }
        }
        let result: Bool? = switch key {
        case .applied: compare(a.appliedAt, b.appliedAt)
        case .lastActivity: compare(a.lastEventAt, b.lastEventAt)
        case .company: compare(a.companyName.lowercased(), b.companyName.lowercased())
        case .role: compare(a.roleTitle.lowercased(), b.roleTitle.lowercased())
        case .status: compare(a.displayStatus.rank, b.displayStatus.rank)
        case .salary: compare(a.salarySortValue, b.salarySortValue)
        }
        return result ?? ((a.appliedAt ?? a.createdAt) > (b.appliedAt ?? b.createdAt))
    }

    /// Applications per calendar day or week (period start → count), oldest
    /// first. Periods with no applications are left out.
    static func counts(_ apps: [ApplicationSummary], per period: ChartPeriod,
                       calendar: Calendar = .current) -> [(start: Date, count: Int)] {
        let groups = Dictionary(grouping: apps.compactMap(\.appliedAt)) {
            calendar.dateInterval(of: period.component, for: $0)?.start ?? $0
        }
        return groups.map { ($0.key, $0.value.count) }.sorted { $0.start < $1.start }
    }
}

/// How the applications-over-time chart groups its bars.
nonisolated enum ChartPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "Day"
    case week = "Week"

    var id: String { rawValue }

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        }
    }

    /// How many weeks fit on screen before the chart scrolls. The window is
    /// whole weeks in both modes, so the weekly axis labels never get cut off.
    var visibleWeeks: Int {
        switch self {
        case .day: 5
        case .week: 12
        }
    }
}
