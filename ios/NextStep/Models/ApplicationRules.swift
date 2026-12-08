import Foundation

/// Business rules the app works out on the device. Ghosting depends on the
/// current time, so it is computed when a row is shown rather than cached:
/// a stored row never goes stale just because days passed while offline.
/// Mirrors the `display_status` rule in the `application_overview` view.
nonisolated enum ApplicationRules {
    static let defaultGhostAfterDays = 21

    /// `.ghosted` for an application still at "applied" with no reply from
    /// the company and no activity for `ghostAfterDays` days; otherwise `status`.
    static func displayStatus(
        status: ApplicationStatus,
        firstResponseAt: Date?,
        lastEventAt: Date?,
        createdAt: Date,
        ghostAfterDays: Int = defaultGhostAfterDays,
        now: Date = .now
    ) -> ApplicationStatus {
        guard status == .applied, firstResponseAt == nil else { return status }
        let lastActivity = lastEventAt ?? createdAt
        let threshold = now.addingTimeInterval(-Double(ghostAfterDays) * 86_400)
        return lastActivity < threshold ? .ghosted : status
    }

    /// When a timeline step can be dated: not before the application was sent,
    /// and not in the future, except an interview, which is dated when it
    /// happens and is often scheduled ahead.
    static func eventDateRange(for kind: EventKind, appliedAt: Date?, now: Date = .now) -> ClosedRange<Date> {
        let upper = kind == .roundScheduled ? Date.distantFuture : now
        let lower = Swift.min(appliedAt ?? .distantPast, upper)
        return lower...upper
    }

    /// The "applied" step is the application itself: it moves with the
    /// application's applied date and goes away only with the application.
    static func canDelete(_ kind: EventKind) -> Bool { kind != .applied }
}
