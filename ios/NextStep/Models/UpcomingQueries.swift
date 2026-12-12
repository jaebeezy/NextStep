import Foundation

/// An interview on an application's timeline.
nonisolated struct UpcomingInterview: Identifiable, Hashable, Sendable {
    enum Group: Int, CaseIterable, Comparable, Sendable {
        case today, tomorrow, thisWeek, later

        var title: String {
            switch self {
            case .today: "Today"
            case .tomorrow: "Tomorrow"
            case .thisWeek: "This Week"
            case .later: "Later"
            }
        }

        static func < (a: Group, b: Group) -> Bool { a.rawValue < b.rawValue }
    }

    let application: ApplicationSummary
    /// The interview step's id.
    let id: UUID
    let date: Date
    let roundType: RoundType?

    /// "Technical interview", "Recruiter screen", "Take-home".
    var title: String {
        guard let roundType else { return "Interview" }
        switch roundType {
        case .recruiterScreen, .takeHome: return roundType.title
        case .other: return "Interview"
        default: return "\(roundType.title) interview"
        }
    }
}

/// What a calendar day holds, for the dots under its date.
nonisolated struct DayMarkers: Equatable, Sendable {
    var upcomingInterview = false
    var pastInterview = false
}

/// Everything the Upcoming tab shows, worked out once from the cache.
nonisolated struct Agenda: Equatable, Sendable {
    /// Every interview, past and future, oldest first. Future interviews on a
    /// closed timeline (after a rejection, say) are left out.
    var interviews: [UpcomingInterview]

    /// Interviews from the start of today on, for the list.
    func upcomingInterviews(now: Date = .now, calendar: Calendar = .current) -> [UpcomingInterview] {
        let today = calendar.startOfDay(for: now)
        return interviews.filter { $0.date >= today }
    }

    /// What the tab's badge counts: today's interviews.
    func badgeCount(now: Date = .now, calendar: Calendar = .current) -> Int {
        interviews.filter { calendar.isDate($0.date, inSameDayAs: now) }.count
    }

    /// One calendar day's interviews.
    func interviews(on day: Date, calendar: Calendar = .current) -> [UpcomingInterview] {
        interviews.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }

    /// The dots for each day, keyed by year, month and day.
    func markers(now: Date = .now, calendar: Calendar = .current) -> [DateComponents: DayMarkers] {
        var markers: [DateComponents: DayMarkers] = [:]
        for interview in interviews {
            let key = Agenda.day(interview.date, calendar)
            if interview.date < now {
                markers[key, default: DayMarkers()].pastInterview = true
            } else {
                markers[key, default: DayMarkers()].upcomingInterview = true
            }
        }
        return markers
    }

    /// A date's year, month and day, the key `markers` uses.
    static func day(_ date: Date, _ calendar: Calendar) -> DateComponents {
        day(calendar.dateComponents([.year, .month, .day], from: date))
    }

    /// Just the year, month and day, so keys compare equal however they
    /// were made: `Calendar.dateComponents` also sets `isLeapMonth`, and
    /// the calendar view adds its calendar and era.
    static func day(_ components: DateComponents) -> DateComponents {
        DateComponents(year: components.year, month: components.month, day: components.day)
    }
}

/// Builds the Upcoming tab's agenda. Pure: `now` is passed in so tests can fix it.
nonisolated enum UpcomingQueries {
    static func agenda(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]],
                       now: Date = .now) -> Agenda {
        var interviews: [UpcomingInterview] = []
        for app in apps {
            let timeline = timelines[app.id] ?? []
            let closed = ApplicationRules.isClosed(timeline)
            for step in timeline where step.kind == .roundScheduled && (!closed || step.occurredAt < now) {
                interviews.append(UpcomingInterview(application: app, id: step.id,
                                                    date: step.occurredAt, roundType: step.roundType))
            }
        }
        return Agenda(interviews: interviews.sorted { $0.date < $1.date })
    }

    /// The day an interview falls on, relative to today.
    static func group(of date: Date, now: Date = .now, calendar: Calendar = .current) -> UpcomingInterview.Group {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return .tomorrow }
        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) { return .thisWeek }
        return .later
    }
}
