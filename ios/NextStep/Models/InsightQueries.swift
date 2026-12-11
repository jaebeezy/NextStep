import Foundation

/// A result worked out from the user's own applications, or how much more
/// data it needs first. One person's history is small, so every insight has
/// a minimum sample below which it says so instead of guessing.
nonisolated enum Insight<Value: Equatable & Sendable>: Equatable, Sendable {
    case ready(Value)
    case needsMore(have: Int, need: Int)

    var value: Value? {
        if case .ready(let value) = self { value } else { nil }
    }
}

/// How long to wait for a reply, from when past replies came.
nonisolated struct ReplyTiming: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let day: Int
        /// The chance a reply still comes, after `day` days without one.
        let chance: Double
    }

    let replies: Int
    /// The day by which 75% of replies had come: a good time to follow up.
    let followUpDay: Int
    /// The first day the chance of a reply is under 10%.
    let giveUpDay: Int
    let curve: [Point]
}

/// Whether following up before hearing back got a reply.
nonisolated struct FollowUpEffect: Equatable, Sendable {
    let followUps: Int
    let replied: Int
}

/// Where applications ended without an offer.
nonisolated enum LossStage: Hashable, Comparable, Sendable {
    /// Ghosted: no reply at all.
    case noReply
    /// Rejected before any reply or interview, usually a resume screen.
    case screenedOut
    /// Rejected after hearing back, before any interview.
    case afterReply
    /// Rejected after this kind of interview, the last one before the rejection.
    case afterInterview(RoundType)

    var title: String {
        switch self {
        case .noReply: "Never replied"
        case .screenedOut: "Rejected at screening"
        case .afterReply: "Rejected after hearing back"
        case .afterInterview(let type): "After \(type.title.lowercased())"
        }
    }

    var isBeforeInterviews: Bool {
        if case .afterInterview = self { false } else { true }
    }

    private var order: Int {
        switch self {
        case .noReply: 0
        case .screenedOut: 1
        case .afterReply: 2
        case .afterInterview(let type): 3 + (RoundType.allCases.firstIndex(of: type) ?? 0)
        }
    }

    static func < (a: LossStage, b: LossStage) -> Bool { a.order < b.order }
}

nonisolated struct LossBreakdown: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        let stage: LossStage
        let count: Int
    }

    /// Of the rounds of a type with a known outcome, how many led on to
    /// another round or an offer.
    struct PassRate: Equatable, Sendable {
        let type: RoundType
        let passed: Int
        let total: Int
    }

    /// In pipeline order.
    let rows: [Row]
    let passRates: [PassRate]

    var total: Int { rows.reduce(0) { $0 + $1.count } }

    /// One line on where most losses happen, and what that points to.
    var summary: String {
        let before = rows.filter(\.stage.isBeforeInterviews).reduce(0) { $0 + $1.count }
        if before * 2 >= total {
            return "Most losses happen before any interview, so your resume and the roles you target matter most."
        }
        let worst = rows.filter { !$0.stage.isBeforeInterviews }.max { $0.count < $1.count }
        if case .afterInterview(let type)? = worst?.stage {
            return "Most losses come after interviews, mostly after \(type.title.lowercased()) rounds."
        }
        return "Most losses come after interviews."
    }
}

/// How long each part of a hiring process usually takes.
nonisolated struct StageTimings: Equatable, Sendable {
    enum Stage: Int, CaseIterable, Sendable {
        /// Applied to the first reply.
        case reply
        /// The first reply to the first interview.
        case firstInterview
        /// An interview to whatever came next: another round or the answer.
        case nextStep
        /// Applied to an offer or a rejection.
        case wholeProcess

        var title: String {
            switch self {
            case .reply: "Applied → first reply"
            case .firstInterview: "Reply → first interview"
            case .nextStep: "Interview → next step"
            case .wholeProcess: "Applied → final answer"
            }
        }
    }

    struct Row: Equatable, Sendable {
        let stage: Stage
        let medianDays: Double
        let count: Int
    }

    /// Stages with at least one measurement, in order.
    let rows: [Row]

    func row(for stage: Stage) -> Row? { rows.first { $0.stage == stage } }
}

/// A live application that has waited longer than usual for its next step.
nonisolated struct SlowApplication: Identifiable, Equatable, Sendable {
    let id: UUID
    let companyName: String
    let roleTitle: String
    let stage: StageTimings.Stage
    /// For a wait after an interview: which kind it was.
    let lastRound: RoundType?
    let days: Int
    let usualDays: Int

    /// "12 days since your technical; usually 5"
    var caption: String {
        let since = switch stage {
        case .reply, .wholeProcess: "since applying"
        case .firstInterview: "since they replied"
        case .nextStep: "since your \(lastRound?.title.lowercased() ?? "interview")"
        }
        return "\(days) days \(since); usually \(usualDays)"
    }
}

/// Insights worked out on the device from the cached applications and their
/// timelines. Pure functions: `now` is passed in so tests can fix it.
nonisolated enum InsightQueries {
    static let minimumReplies = 5
    static let minimumFollowUps = 3
    static let minimumLosses = 3
    /// A stage needs this many measurements before a wait is called slow.
    static let minimumStageSamples = 3
    /// How long after a follow-up a reply still counts as caused by it.
    static let followUpWindowDays = 14

    private static let day: TimeInterval = 86_400

    // MARK: Building blocks

    /// The company's first step of any kind: a reply, an interview, a
    /// rejection or an offer. The server's `first_response_at` means the same.
    static func firstReply(in timeline: [TimelineEvent]) -> TimelineEvent? {
        timeline.filter { $0.kind.actor == "company" }.min { $0.occurredAt < $1.occurredAt }
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    private static func days(from start: Date, to end: Date) -> Double {
        max(0, end.timeIntervalSince(start)) / day
    }

    private static func sorted(_ timeline: [TimelineEvent]?) -> [TimelineEvent] {
        (timeline ?? []).sorted { $0.occurredAt < $1.occurredAt }
    }

    // MARK: When to follow up

    /// A Kaplan–Meier estimate of time to reply. Applications still waiting
    /// count only for the days they have waited so far, so recent ones don't
    /// read as "no reply". Withdrawing ends the wait too.
    static func replyTiming(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]],
                            now: Date = .now) -> Insight<ReplyTiming> {
        var waits: [(days: Int, replied: Bool)] = []
        for app in apps where app.status != .saved {
            guard let applied = app.appliedAt else { continue }
            let timeline = sorted(timelines[app.id])
            if let reply = firstReply(in: timeline) {
                waits.append((Int(days(from: applied, to: min(reply.occurredAt, now))), true))
            } else {
                let end = timeline.first { $0.kind == .withdrawn }?.occurredAt ?? now
                waits.append((Int(days(from: applied, to: min(end, now))), false))
            }
        }

        let replyDays = waits.filter(\.replied).map(\.days)
        guard replyDays.count >= minimumReplies, let lastReplyDay = replyDays.max() else {
            return .needsMore(have: replyDays.count, need: minimumReplies)
        }

        // survival[d]: the share still without a reply after day d.
        var survival: [Double] = []
        var still = 1.0
        for d in 0...lastReplyDay {
            let atRisk = waits.filter { $0.days >= d }.count
            let replied = waits.filter { $0.replied && $0.days == d }.count
            if atRisk > 0 { still *= 1 - Double(replied) / Double(atRisk) }
            survival.append(still)
        }
        let neverReplies = survival[lastReplyDay]
        let eventually = 1 - neverReplies
        let chance = survival.map { $0 > 0 ? ($0 - neverReplies) / $0 : 0 }

        let followUpDay = survival.firstIndex { 1 - $0 >= 0.75 * eventually - 1e-9 } ?? lastReplyDay
        let giveUpDay = chance.firstIndex { $0 < 0.10 } ?? lastReplyDay
        return .ready(ReplyTiming(
            replies: replyDays.count, followUpDay: followUpDay, giveUpDay: giveUpDay,
            curve: chance.enumerated().map { ReplyTiming.Point(day: $0.offset, chance: $0.element) }))
    }

    /// Of the applications followed up before any reply, how many got one
    /// within two weeks of the follow-up. Follow-ups still inside that window
    /// with no reply yet don't count either way.
    static func followUpEffect(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]],
                               now: Date = .now) -> Insight<FollowUpEffect> {
        let window = Double(followUpWindowDays) * day
        var total = 0
        var replied = 0
        for app in apps {
            let timeline = sorted(timelines[app.id])
            guard let followUp = timeline.first(where: { $0.kind == .followUp }) else { continue }
            let reply = firstReply(in: timeline)
            if let reply, reply.occurredAt < followUp.occurredAt { continue }  // already heard back
            if let reply, reply.occurredAt <= followUp.occurredAt.addingTimeInterval(window) {
                total += 1
                replied += 1
            } else if followUp.occurredAt.addingTimeInterval(window) <= now {
                total += 1
            }
        }
        guard total >= minimumFollowUps else { return .needsMore(have: total, need: minimumFollowUps) }
        return .ready(FollowUpEffect(followUps: total, replied: replied))
    }

    // MARK: Where you're losing

    static func losses(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]]) -> Insight<LossBreakdown> {
        var counts: [LossStage: Int] = [:]
        var rounds: [RoundType: (passed: Int, total: Int)] = [:]

        for app in apps {
            let timeline = sorted(timelines[app.id])

            // How each interview turned out: another round or an offer after
            // it is a pass, a rejection a fail; otherwise it's still open.
            let scheduled = timeline.filter { $0.kind == .roundScheduled }
            for (index, round) in scheduled.enumerated() {
                let type = round.roundType ?? .other
                let later = timeline.filter { $0.occurredAt >= round.occurredAt }
                if index + 1 < scheduled.count || later.contains(where: { $0.kind == .offerReceived }) {
                    rounds[type, default: (0, 0)].passed += 1
                    rounds[type, default: (0, 0)].total += 1
                } else if later.contains(where: { $0.kind == .rejected }) {
                    rounds[type, default: (0, 0)].total += 1
                }
            }

            if app.displayStatus == .ghosted {
                counts[.noReply, default: 0] += 1
                continue
            }
            guard let rejection = timeline.first(where: { $0.kind == .rejected }) else { continue }
            let before = timeline.filter { $0.id != rejection.id && $0.occurredAt <= rejection.occurredAt }
            let stage: LossStage = if let round = before.last(where: { $0.kind == .roundScheduled }) {
                .afterInterview(round.roundType ?? .other)
            } else if before.contains(where: { $0.kind.actor == "company" }) {
                .afterReply
            } else {
                .screenedOut
            }
            counts[stage, default: 0] += 1
        }

        let total = counts.values.reduce(0, +)
        guard total >= minimumLosses else { return .needsMore(have: total, need: minimumLosses) }
        return .ready(LossBreakdown(
            rows: counts.keys.sorted().map { LossBreakdown.Row(stage: $0, count: counts[$0] ?? 0) },
            passRates: RoundType.allCases.compactMap { type in
                rounds[type].map { LossBreakdown.PassRate(type: type, passed: $0.passed, total: $0.total) }
            }))
    }

    // MARK: How long processes take

    /// The median length of each stage. Only steps that have happened count:
    /// an interview booked for next week isn't a measurement yet.
    static func stageTimings(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]],
                             now: Date = .now) -> StageTimings {
        var samples: [StageTimings.Stage: [Double]] = [:]
        for app in apps where app.status != .saved {
            guard let applied = app.appliedAt else { continue }
            let timeline = sorted(timelines[app.id]).filter { $0.occurredAt <= now }
            let reply = firstReply(in: timeline)
            let rounds = timeline.filter { $0.kind == .roundScheduled }
            let answer = timeline.first { $0.kind == .offerReceived || $0.kind == .rejected }

            if let reply {
                samples[.reply, default: []].append(days(from: applied, to: reply.occurredAt))
                if let first = rounds.first, first.id != reply.id {
                    samples[.firstInterview, default: []].append(days(from: reply.occurredAt, to: first.occurredAt))
                }
            }
            for (round, next) in zip(rounds, rounds.dropFirst()) {
                samples[.nextStep, default: []].append(days(from: round.occurredAt, to: next.occurredAt))
            }
            if let last = rounds.last,
               let after = timeline.first(where: {
                   ($0.kind == .offerReceived || $0.kind == .rejected) && $0.occurredAt >= last.occurredAt }) {
                samples[.nextStep, default: []].append(days(from: last.occurredAt, to: after.occurredAt))
            }
            if let answer {
                samples[.wholeProcess, default: []].append(days(from: applied, to: answer.occurredAt))
            }
        }
        return StageTimings(rows: StageTimings.Stage.allCases.compactMap { stage in
            guard let values = samples[stage], let median = median(values) else { return nil }
            return StageTimings.Row(stage: stage, medianDays: median, count: values.count)
        })
    }

    /// The application, if it's still waiting on the company and has waited
    /// clearly longer than usual: over 1.5 times the median for its stage,
    /// and at least 3 days over it. Nothing is flagged when the next step is
    /// already booked or the stage has too few measurements.
    static func slowWait(for app: ApplicationSummary, timeline: [TimelineEvent], timings: StageTimings,
                         now: Date = .now) -> SlowApplication? {
        guard [.applied, .screening, .interviewing].contains(app.displayStatus),
              let applied = app.appliedAt,
              !ApplicationRules.isClosed(timeline) else { return nil }
        let events = sorted(timeline)
        if events.contains(where: { $0.kind == .roundScheduled && $0.occurredAt > now }) { return nil }

        let past = events.filter { $0.occurredAt <= now }
        let lastRound = past.last { $0.kind == .roundScheduled }
        let (stage, since): (StageTimings.Stage, Date) = if let reply = firstReply(in: past) {
            if let lastRound { (.nextStep, lastRound.occurredAt) } else { (.firstInterview, reply.occurredAt) }
        } else {
            (.reply, applied)
        }

        guard let usual = timings.row(for: stage), usual.count >= minimumStageSamples else { return nil }
        let waited = days(from: since, to: now)
        guard waited > usual.medianDays * 1.5, waited - usual.medianDays >= 3 else { return nil }
        return SlowApplication(id: app.id, companyName: app.companyName, roleTitle: app.roleTitle,
                               stage: stage, lastRound: stage == .nextStep ? lastRound?.roundType : nil,
                               days: Int(waited), usualDays: Int(usual.medianDays.rounded()))
    }

    /// Every slow application, the most overdue first.
    static func slowApplications(_ apps: [ApplicationSummary], timelines: [UUID: [TimelineEvent]],
                                 timings: StageTimings, now: Date = .now) -> [SlowApplication] {
        apps.compactMap { slowWait(for: $0, timeline: timelines[$0.id] ?? [], timings: timings, now: now) }
            .sorted { Double($0.days) / Double(max($0.usualDays, 1)) > Double($1.days) / Double(max($1.usualDays, 1)) }
    }
}
