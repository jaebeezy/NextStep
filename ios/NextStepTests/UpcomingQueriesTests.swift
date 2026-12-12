import Foundation
import Testing
@testable import NextStep

struct UpcomingQueriesTests {
    /// Thursday, December 10, at noon UTC. Weeks start on Sunday.
    let now = date("2026-12-10")
    let calendar = utcCalendar
    private let hour: TimeInterval = 3_600

    private func agenda(_ history: History) -> Agenda {
        UpcomingQueries.agenda(history.apps, timelines: history.timelines, now: now)
    }

    // MARK: Interviews

    @Test func groupsInterviewsByDay() {
        func group(_ date: Date) -> UpcomingInterview.Group {
            UpcomingQueries.group(of: date, now: now, calendar: calendar)
        }
        #expect(group(now.addingTimeInterval(6 * hour)) == .today)
        #expect(group(date("2026-12-11")) == .tomorrow)
        #expect(group(date("2026-12-12")) == .thisWeek)
        #expect(group(date("2026-12-13")) == .later)  // Sunday starts a new week
    }

    @Test func listsInterviewsFromTheStartOfToday() {
        var history = History()
        let earlierToday = TimelineEvent(id: UUID(), kind: .roundScheduled, occurredAt: now - 4 * hour,
                                         note: nil, roundType: .recruiterScreen)
        history.add(applied: "2026-11-20", status: .interviewing,
                    timeline((.roundScheduled, "2026-12-05"), (.roundScheduled, "2026-12-15")) + [earlierToday])
        let agenda = agenda(history)

        #expect(agenda.interviews.count == 3)
        let upcoming = agenda.upcomingInterviews(now: now, calendar: calendar)
        #expect(upcoming.map(\.date) == [now - 4 * hour, date("2026-12-15")])
        #expect(upcoming.first?.title == "Recruiter screen")
    }

    @Test func aClosedTimelineKeepsOnlyPastInterviews() {
        var history = History()
        history.add(applied: "2026-11-20", status: .rejected,
                    timeline((.roundScheduled, "2026-12-01"), (.rejected, "2026-12-03"),
                             (.roundScheduled, "2026-12-15")))
        let agenda = agenda(history)
        #expect(agenda.interviews.map(\.date) == [date("2026-12-01")])
        #expect(agenda.upcomingInterviews(now: now, calendar: calendar).isEmpty)
    }

    // MARK: The calendar

    @Test func markersShowPastAndUpcomingInterviews() {
        var history = History()
        history.add(applied: "2026-11-20", status: .interviewing,
                    timeline((.roundScheduled, "2026-12-05"), (.roundScheduled, "2026-12-12")))
        let markers = agenda(history).markers(now: now, calendar: calendar)
        func day(_ text: String) -> DayMarkers? { markers[Agenda.day(date(text), calendar)] }

        #expect(day("2026-12-05") == DayMarkers(pastInterview: true))
        #expect(day("2026-12-12") == DayMarkers(upcomingInterview: true))
        #expect(day("2026-12-09") == nil)
    }

    @Test func aDayListsItsInterviewsAndTheBadgeCountsToday() {
        var history = History()
        let later = TimelineEvent(id: UUID(), kind: .roundScheduled, occurredAt: now + 3 * hour,
                                  note: nil, roundType: .technical)
        history.add(applied: "2026-11-20", status: .interviewing,
                    timeline((.roundScheduled, "2026-12-12")) + [later])
        let agenda = agenda(history)
        #expect(agenda.interviews(on: now, calendar: calendar).map(\.date) == [now + 3 * hour])
        #expect(agenda.interviews(on: date("2026-12-11"), calendar: calendar).isEmpty)
        #expect(agenda.badgeCount(now: now, calendar: calendar) == 1)
    }
}
