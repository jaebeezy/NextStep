import Foundation
import Testing
@testable import NextStep

/// A timeline from (kind, day) pairs; interviews get a round type.
func timeline(_ steps: (EventKind, String)..., round: RoundType = .technical) -> [TimelineEvent] {
    steps.map { kind, day in
        TimelineEvent(id: UUID(), kind: kind, occurredAt: date(day), note: nil,
                      roundType: kind == .roundScheduled ? round : nil)
    }
}

/// Applications with their timelines, keyed the way the store keeps them.
struct History {
    var apps: [ApplicationSummary] = []
    var timelines: [UUID: [TimelineEvent]] = [:]

    mutating func add(applied: String, status: ApplicationStatus = .applied,
                      displayStatus: ApplicationStatus? = nil, _ events: [TimelineEvent] = []) {
        let app = makeApplication(status: status, displayStatus: displayStatus, appliedAt: date(applied))
        apps.append(app)
        timelines[app.id] = timeline((.applied, applied)) + events
    }
}

struct ReplyTimingTests {
    let now = date("2026-12-31")

    /// Five replies after 2, 4, 6, 8 and 10 days, and `silent` applications
    /// from early November that never heard back.
    func history(silent: Int) -> History {
        var history = History()
        for (index, wait) in [2, 4, 6, 8, 10].enumerated() {
            let applied = "2026-11-0\(index + 1)"
            let reply = date(applied).addingTimeInterval(Double(wait) * 86_400)
            history.add(applied: applied, status: .screening,
                        [TimelineEvent(id: UUID(), kind: .response, occurredAt: reply, note: nil)])
        }
        for _ in 0..<silent { history.add(applied: "2026-11-01", displayStatus: .ghosted) }
        return history
    }

    @Test func needsFiveReplies() {
        var history = History()
        history.add(applied: "2026-11-01", status: .screening, timeline((.response, "2026-11-03")))
        #expect(InsightQueries.replyTiming(history.apps, timelines: history.timelines, now: now)
                == .needsMore(have: 1, need: 5))
    }

    @Test func followUpWhenMostRepliesHaveCome() throws {
        let history = history(silent: 0)
        let result = try #require(InsightQueries.replyTiming(history.apps, timelines: history.timelines,
                                                             now: now).value)
        #expect(result.replies == 5)
        #expect(result.followUpDay == 8)   // 4 of 5 replies by day 8
        // Everyone replied, so after the last reply day nothing more is expected.
        #expect(result.curve.last?.chance == 0)
        #expect(result.curve.first?.chance == 1)
    }

    @Test func silenceLowersTheChanceAsDaysPass() throws {
        let history = history(silent: 5)
        let result = try #require(InsightQueries.replyTiming(history.apps, timelines: history.timelines,
                                                             now: now).value)
        // Half of all applications ever replied, so at first a reply is a coin flip.
        #expect(abs(result.curve[0].chance - 0.5) < 0.001)
        #expect(result.curve[5].chance < result.curve[1].chance)
        #expect(result.giveUpDay == 10)
    }

    @Test func aRecentApplicationIsNotANo() throws {
        var recent = history(silent: 0)
        // Applied two days ago: it hasn't had time to hear back yet.
        recent.add(applied: "2026-12-29")
        let result = try #require(InsightQueries.replyTiming(recent.apps, timelines: recent.timelines,
                                                             now: now).value)
        #expect(result.curve.last?.chance == 0)
        #expect(result.curve[3].chance == 1)   // past its 2 days, it no longer counts
    }

    @Test func savedApplicationsDontCount() {
        var history = history(silent: 0)
        history.apps = history.apps.map { _ in makeApplication(status: .saved) }
        #expect(InsightQueries.replyTiming(history.apps, timelines: history.timelines, now: now)
                == .needsMore(have: 0, need: 5))
    }
}

struct FollowUpEffectTests {
    let now = date("2026-12-31")

    @Test func countsRepliesWithinTwoWeeksOfAFollowUp() throws {
        var history = History()
        history.add(applied: "2026-11-01", timeline((.followUp, "2026-11-10"), (.response, "2026-11-15")))
        history.add(applied: "2026-11-01", timeline((.followUp, "2026-11-10"), (.response, "2026-12-20")))
        history.add(applied: "2026-11-01", timeline((.followUp, "2026-11-10")))
        // Still inside the window: no verdict yet.
        history.add(applied: "2026-12-01", timeline((.followUp, "2026-12-25")))
        // Followed up after hearing back: not a follow-up for a reply.
        history.add(applied: "2026-11-01", timeline((.response, "2026-11-05"), (.followUp, "2026-11-10")))

        let effect = try #require(InsightQueries.followUpEffect(history.apps, timelines: history.timelines,
                                                                now: now).value)
        #expect(effect == FollowUpEffect(followUps: 3, replied: 1))
    }

    @Test func needsThreeFollowUps() {
        var history = History()
        history.add(applied: "2026-11-01", timeline((.followUp, "2026-11-10")))
        #expect(InsightQueries.followUpEffect(history.apps, timelines: history.timelines, now: now)
                == .needsMore(have: 1, need: 3))
    }
}

struct LossTests {
    @Test func sortsEachLossByWhereItHappened() throws {
        var history = History()
        history.add(applied: "2026-11-01", displayStatus: .ghosted)
        history.add(applied: "2026-11-01", status: .rejected, timeline((.rejected, "2026-11-04")))
        history.add(applied: "2026-11-01", status: .rejected,
                    timeline((.response, "2026-11-03"), (.rejected, "2026-11-06")))
        history.add(applied: "2026-11-01", status: .rejected,
                    timeline((.response, "2026-11-03"), (.roundScheduled, "2026-11-10"), (.rejected, "2026-11-14"),
                             round: .technical))
        history.add(applied: "2026-11-01", status: .rejected,
                    timeline((.roundScheduled, "2026-11-08"), (.roundScheduled, "2026-11-15"),
                             (.rejected, "2026-11-20"), round: .technical))
        history.add(applied: "2026-11-01", status: .interviewing, timeline((.roundScheduled, "2026-11-10")))

        let losses = try #require(InsightQueries.losses(history.apps, timelines: history.timelines).value)
        #expect(losses.rows == [
            .init(stage: .noReply, count: 1),
            .init(stage: .screenedOut, count: 1),
            .init(stage: .afterReply, count: 1),
            .init(stage: .afterInterview(.technical), count: 2),
        ])
        #expect(losses.total == 5)
        #expect(losses.summary.hasPrefix("Most losses happen before any interview"))
        // Technical rounds: one led to a second round, two ended in rejection,
        // and the one still open doesn't count.
        #expect(losses.passRates == [.init(type: .technical, passed: 1, total: 3)])
    }

    @Test func pointsAtTheRoundWhereMostLossesHappen() throws {
        var history = History()
        history.add(applied: "2026-11-01", displayStatus: .ghosted)
        for _ in 0..<2 {
            history.add(applied: "2026-11-01", status: .rejected,
                        timeline((.roundScheduled, "2026-11-08"), (.rejected, "2026-11-12"), round: .systemDesign))
        }
        let losses = try #require(InsightQueries.losses(history.apps, timelines: history.timelines).value)
        #expect(losses.summary == "Most losses come after interviews, mostly after system design rounds.")
    }

    @Test func anOfferIsAPass() throws {
        var history = History()
        for _ in 0..<3 { history.add(applied: "2026-11-01", displayStatus: .ghosted) }
        history.add(applied: "2026-11-01", status: .offer,
                    timeline((.roundScheduled, "2026-11-08"), (.offerReceived, "2026-11-12"), round: .onsite))
        let losses = try #require(InsightQueries.losses(history.apps, timelines: history.timelines).value)
        #expect(losses.passRates == [.init(type: .onsite, passed: 1, total: 1)])
    }

    @Test func needsThreeLosses() {
        var history = History()
        history.add(applied: "2026-11-01", displayStatus: .ghosted)
        #expect(InsightQueries.losses(history.apps, timelines: history.timelines) == .needsMore(have: 1, need: 3))
    }
}

struct StageTimingTests {
    let now = date("2026-12-31")

    /// Three finished processes: replies after 4, 6 and 8 days, an interview
    /// 3 days later, and an answer 5 days after that.
    func finished() -> History {
        var history = History()
        for wait in [4, 6, 8] {
            let reply = date("2026-11-01").addingTimeInterval(Double(wait) * 86_400)
            let round = reply.addingTimeInterval(3 * 86_400)
            history.add(applied: "2026-11-01", status: .rejected, [
                TimelineEvent(id: UUID(), kind: .response, occurredAt: reply, note: nil),
                TimelineEvent(id: UUID(), kind: .roundScheduled, occurredAt: round, note: nil, roundType: .technical),
                TimelineEvent(id: UUID(), kind: .rejected, occurredAt: round.addingTimeInterval(5 * 86_400), note: nil),
            ])
        }
        return history
    }

    @Test func mediansForEachStage() {
        let history = finished()
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        #expect(timings.row(for: .reply) == .init(stage: .reply, medianDays: 6, count: 3))
        #expect(timings.row(for: .firstInterview)?.medianDays == 3)
        #expect(timings.row(for: .nextStep)?.medianDays == 5)
        #expect(timings.row(for: .wholeProcess)?.medianDays == 14)
    }

    @Test func aBookedInterviewIsNotMeasuredYet() {
        var history = History()
        history.add(applied: "2026-12-20", status: .interviewing,
                    timeline((.response, "2026-12-22"), (.roundScheduled, "2027-01-05")))
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        #expect(timings.row(for: .reply)?.count == 1)
        #expect(timings.row(for: .firstInterview) == nil)
    }

    @Test func flagsAWaitWellPastTheUsual() throws {
        var history = finished()
        // Interviewed 12 days ago; the usual wait after an interview is 5.
        history.add(applied: "2026-12-01", status: .interviewing,
                    timeline((.response, "2026-12-05"), (.roundScheduled, "2026-12-19")))
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        let slow = InsightQueries.slowApplications(history.apps, timelines: history.timelines,
                                                   timings: timings, now: now)
        let wait = try #require(slow.first)
        #expect(slow.count == 1)
        #expect(wait.stage == .nextStep)
        #expect(wait.caption == "12 days since your technical; usually 5")
    }

    @Test func aShortWaitIsNotSlow() {
        var history = finished()
        history.add(applied: "2026-12-27")   // 4 days; replies usually take 6
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        #expect(InsightQueries.slowApplications(history.apps, timelines: history.timelines,
                                                timings: timings, now: now).isEmpty)
    }

    @Test func nothingIsSlowWithTooFewMeasurements() {
        var history = History()
        history.add(applied: "2026-11-01", status: .screening, timeline((.response, "2026-11-03")))
        history.add(applied: "2026-12-01")
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        #expect(InsightQueries.slowApplications(history.apps, timelines: history.timelines,
                                                timings: timings, now: now).isEmpty)
    }

    @Test func finishedGhostedOrBookedApplicationsAreNeverSlow() {
        var history = finished()
        history.add(applied: "2026-11-01", displayStatus: .ghosted)
        history.add(applied: "2026-12-01", status: .withdrawn, timeline((.withdrawn, "2026-12-02")))
        history.add(applied: "2026-11-01", status: .interviewing,
                    timeline((.response, "2026-11-05"), (.roundScheduled, "2027-01-05")))
        let timings = InsightQueries.stageTimings(history.apps, timelines: history.timelines, now: now)
        #expect(InsightQueries.slowApplications(history.apps, timelines: history.timelines,
                                                timings: timings, now: now).isEmpty)
    }
}
