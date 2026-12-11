import Foundation
import Observation

/// The app's state: what the screens show, kept in step with a repository.
///
/// Stale-while-revalidate: `load()` shows what's on the device at once, then
/// syncs in the background. Repeat refreshes within `freshness` are skipped
/// unless forced (pull to refresh, or after a write).
@Observable
final class JobStore {
    /// How long synced data counts as fresh enough to skip another sync.
    static let freshness: TimeInterval = 30

    private(set) var applications: [ApplicationSummary] = []
    private(set) var stats: DashboardStats?
    private(set) var funnel: [FunnelLink] = []
    private(set) var hasLoaded = false
    private(set) var lastSyncedAt: Date?
    var errorMessage: String?

    private var timelines: [UUID: [TimelineEvent]] = [:]
    @ObservationIgnored private let repository: ApplicationRepository
    @ObservationIgnored private let now: () -> Date

    init(repository: ApplicationRepository, now: @escaping () -> Date = Date.init) {
        self.repository = repository
        self.now = now
    }

    /// Shows the cached data immediately, then refreshes it.
    func load() async {
        do {
            show(try repository.cached())
            if lastSyncedAt != nil { hasLoaded = true }
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Syncs with the server unless the data is still fresh. On failure the
    /// cached data stays on screen.
    func refresh(force: Bool = false) async {
        if !force, let last = lastSyncedAt, now().timeIntervalSince(last) < Self.freshness { return }
        do {
            show(try await repository.sync())
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        hasLoaded = true
    }

    /// Every cached timeline, by application, for the insights.
    var allTimelines: [UUID: [TimelineEvent]] { timelines }

    /// An application's timeline, oldest first, from the cache.
    func events(for applicationID: UUID) -> [TimelineEvent] {
        timelines[applicationID] ?? []
    }

    func logApplication(_ input: ApplicationInput) async throws {
        try await repository.logApplication(input)
        await refresh(force: true)
    }

    func updateApplication(_ input: ApplicationInput) async throws {
        try await repository.updateApplication(input)
        await refresh(force: true)
    }

    /// Adds a step to the timeline; the database recomputes the status.
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date = .now) async throws {
        try await repository.logEvent(kind, for: applicationID, at: date)
        await refresh(force: true)
    }

    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        try await repository.scheduleRound(type, at: date, for: applicationID)
        await refresh(force: true)
    }

    /// Moves a step to another date (and an interview to another type); the
    /// database recomputes the status.
    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType? = nil) async throws {
        try await repository.updateEvent(eventID, at: date, roundType: roundType)
        await refresh(force: true)
    }

    /// Removes a step from the timeline; the database recomputes the status.
    func deleteEvent(_ eventID: UUID) async throws {
        try await repository.deleteEvent(eventID)
        await refresh(force: true)
    }

    /// Removes an application and its timeline from every screen.
    func deleteApplication(_ applicationID: UUID) async throws {
        try await repository.deleteApplication(applicationID)
        await refresh(force: true)
    }

    /// Forgets everything, on screen and on the device (on sign-out), so the
    /// next account starts empty.
    func clear() throws {
        show(.empty)
        hasLoaded = false
        errorMessage = nil
        try repository.clear()
    }

    private func show(_ snapshot: ApplicationSnapshot) {
        applications = snapshot.applications
        stats = snapshot.stats
        funnel = snapshot.funnel
        timelines = snapshot.events
        lastSyncedAt = snapshot.lastSyncedAt
    }
}
