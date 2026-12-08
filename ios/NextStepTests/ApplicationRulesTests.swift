import Foundation
import Testing
@testable import NextStep

/// The ghosting rule, worked out on the device at read time.
struct ApplicationRulesTests {
    let now = date("2026-12-22")

    func status(_ status: ApplicationStatus = .applied, response: Date? = nil,
                lastEvent: Date? = date("2026-12-01"), days: Int = 21) -> ApplicationStatus {
        ApplicationRules.displayStatus(status: status, firstResponseAt: response, lastEventAt: lastEvent,
                                       createdAt: date("2026-11-01"), ghostAfterDays: days, now: now)
    }

    @Test func silentPastTheThresholdIsGhosted() {
        #expect(status(lastEvent: date("2026-11-30")) == .ghosted)
    }

    @Test func exactlyAtTheThresholdIsNotYet() {
        // Noon to noon, exactly 21 days.
        #expect(status(lastEvent: date("2026-12-01")) == .applied)
    }

    @Test func aReplyMeansNeverGhosted() {
        #expect(status(response: date("2026-11-02"), lastEvent: date("2026-11-02")) == .applied)
    }

    @Test(arguments: [ApplicationStatus.screening, .interviewing, .offer, .rejected, .withdrawn, .saved])
    func onlyAppliedCanBeGhosted(_ other: ApplicationStatus) {
        #expect(status(other, lastEvent: date("2026-01-01")) == other)
    }

    @Test func usesTheUsersThreshold() {
        #expect(status(lastEvent: date("2026-12-10"), days: 7) == .ghosted)
        #expect(status(lastEvent: date("2026-12-10"), days: 30) == .applied)
    }

    @Test func fallsBackToCreationWithoutEvents() {
        #expect(status(lastEvent: nil) == .ghosted)   // created 2026-11-01
    }
}

/// When a timeline step can be dated, and which steps can be deleted.
struct EventDateRuleTests {
    let applied = date("2026-11-01")
    let now = date("2026-12-08")

    @Test func aReplyFallsBetweenApplyingAndNow() {
        let range = ApplicationRules.eventDateRange(for: .response, appliedAt: applied, now: now)
        #expect(range == applied...now)
    }

    @Test func anInterviewCanBeInTheFuture() {
        let range = ApplicationRules.eventDateRange(for: .roundScheduled, appliedAt: applied, now: now)
        #expect(range.lowerBound == applied)
        #expect(range.contains(date("2027-01-15")))
    }

    @Test func withoutAnAppliedDateOnlyTheFutureIsOff() {
        let range = ApplicationRules.eventDateRange(for: .rejected, appliedAt: nil, now: now)
        #expect(range.contains(date("2020-01-01")))
        #expect(!range.contains(date("2026-12-09")))
    }

    @Test func onlyTheAppliedStepStays() {
        #expect(!ApplicationRules.canDelete(.applied))
        #expect(ApplicationRules.canDelete(.response))
        #expect(ApplicationRules.canDelete(.roundScheduled))
    }
}
