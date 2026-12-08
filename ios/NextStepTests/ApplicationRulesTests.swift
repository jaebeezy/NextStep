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
