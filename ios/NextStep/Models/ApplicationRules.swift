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
}
