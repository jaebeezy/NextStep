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

/// Which steps can be added next, given the timeline so far.
struct LoggingRuleTests {
    func timeline(_ kinds: EventKind...) -> [TimelineEvent] {
        kinds.map { TimelineEvent(id: UUID(), kind: $0, occurredAt: date("2026-12-01"), note: nil) }
    }

    @Test func heardBackIsOnlyTheFirstReply() {
        #expect(ApplicationRules.canLog(.response, on: timeline(.applied), status: .applied))
        #expect(!ApplicationRules.canLog(.response, on: timeline(.applied, .response), status: .screening))
        // Interviews and follow-ups can still repeat.
        let replied = timeline(.applied, .response, .roundScheduled)
        #expect(ApplicationRules.canLog(.roundScheduled, on: replied, status: .interviewing))
        #expect(ApplicationRules.canLog(.followUp, on: replied, status: .interviewing))
    }

    @Test(arguments: [EventKind.response, .roundScheduled, .offerReceived, .rejected, .followUp, .withdrawn,
                      .offerAccepted, .offerDeclined])
    func nothingFollowsARejection(_ kind: EventKind) {
        let rejected = timeline(.applied, .response, .roundScheduled, .roundScheduled, .rejected)
        #expect(ApplicationRules.isClosed(rejected))
        #expect(!ApplicationRules.canLog(kind, on: rejected, status: .rejected))
    }

    @Test(arguments: [EventKind.withdrawn, .offerAccepted])
    func withdrawingOrAcceptingAlsoEndsIt(_ ending: EventKind) {
        let closed = timeline(.applied, .response, .offerReceived, ending)
        #expect(ApplicationRules.closingStep(of: closed)?.kind == ending)
        #expect(!ApplicationRules.canLog(.followUp, on: closed, status: .offer))
    }

    @Test func anOpenTimelineIsNotClosed() {
        let open = timeline(.applied, .response, .roundScheduled, .offerReceived, .offerDeclined)
        #expect(!ApplicationRules.isClosed(open))
        #expect(ApplicationRules.closingStep(of: open) == nil)
    }

    @Test func theFooterNamesTheStepThatEndedIt() {
        #expect(ApplicationDetailView.closedFooter(for: .rejected)
                == "A rejection ends the timeline. To log more, delete the Rejected step.")
        #expect(ApplicationDetailView.closedFooter(for: .withdrawn)
                == "Withdrawing ends the timeline. To log more, delete the Withdrew step.")
        #expect(ApplicationDetailView.closedFooter(for: .offerAccepted)
                == "Accepting an offer ends the timeline. To log more, delete the Accepted offer step.")
    }

    @Test func acceptingOrDecliningNeedsAnOffer() {
        let offered = timeline(.applied, .offerReceived)
        #expect(ApplicationRules.canLog(.offerAccepted, on: offered, status: .offer))
        #expect(ApplicationRules.canLog(.offerDeclined, on: offered, status: .offer))
        #expect(!ApplicationRules.canLog(.offerAccepted, on: timeline(.applied), status: .applied))
    }
}
