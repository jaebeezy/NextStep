import Foundation
import SwiftData

/// `ApplicationRepository` backed by an on-device SwiftData store.
///
/// - Reads come only from the device, so screens show data instantly and
///   offline.
/// - `sync()` pulls just the rows that changed since the last sync (a delta
///   on the server's change time), upserts them, and removes the ones the
///   server marked deleted.
/// - Writes go to the server, which owns the business rules; the next sync
///   brings back the result.
final class CachedApplicationRepository: ApplicationRepository {
    /// Rows asked for per request while paging through changes.
    static let pageSize = 500
    /// Each sync re-reads this far before the cursor. A write whose
    /// transaction started earlier but committed after the last sync has an
    /// older change time; the overlap still catches it. Upserts make the
    /// repeats harmless.
    static let overlap: TimeInterval = 60

    private let remote: ApplicationRemote
    private let context: ModelContext
    private let now: () -> Date

    init(remote: ApplicationRemote, container: ModelContainer, now: @escaping () -> Date = Date.init) {
        self.remote = remote
        self.context = ModelContext(container)
        self.context.autosaveEnabled = false
        self.now = now
    }

    enum SyncError: LocalizedError {
        case notSignedIn
        var errorDescription: String? { "You're signed out. Sign in again to sync." }
    }

    // MARK: Reads

    func cached() throws -> ApplicationSnapshot {
        guard let state = try existingState() else { return .empty }
        // Never show one account's data to another.
        if let owner = state.ownerID, let user = remote.currentUserID, owner != user {
            return .empty
        }

        let time = now()
        let applications = try context.fetch(FetchDescriptor<CachedApplication>())
            .map { $0.summary(now: time) }
            .sorted { ($0.appliedAt ?? $0.createdAt) > ($1.appliedAt ?? $1.createdAt) }
        var timelines: [UUID: [TimelineEvent]] = [:]
        for event in try context.fetch(FetchDescriptor<CachedEvent>(sortBy: [SortDescriptor(\.occurredAt)])) {
            if let timelineEvent = event.timelineEvent {
                timelines[event.applicationID, default: []].append(timelineEvent)
            }
        }
        let decoder = JSONDecoder()
        return ApplicationSnapshot(
            applications: applications,
            stats: state.statsJSON.flatMap { try? decoder.decode(DashboardStats.self, from: $0) },
            funnel: state.funnelJSON.flatMap { try? decoder.decode([FunnelLink].self, from: $0) } ?? [],
            events: timelines,
            lastSyncedAt: state.lastSyncedAt)
    }

    // MARK: Sync

    func sync() async throws -> ApplicationSnapshot {
        guard let user = remote.currentUserID else { throw SyncError.notSignedIn }
        let state: SyncState
        if let existing = try existingState(), existing.ownerID == user {
            state = existing
            // Cached events from before a format change lack newer fields
            // (like interview types): download every event once more.
            if (existing.eventsFormat ?? 1) < SyncState.currentEventsFormat {
                existing.eventsCursor = nil
                existing.eventsFormat = SyncState.currentEventsFormat
            }
        } else {
            // First sync, or a different account signed in: start over empty.
            try wipe()
            state = SyncState()
            state.ownerID = user
            context.insert(state)
            try context.save()
        }

        // Download everything first, then apply it in one save, so a failed
        // request leaves the cache and cursors exactly as they were.
        let appsSince = state.applicationsCursor.map { $0.addingTimeInterval(-Self.overlap) }
        let eventsSince = state.eventsCursor.map { $0.addingTimeInterval(-Self.overlap) }
        async let statsRequest = remote.dashboardStats()
        async let funnelRequest = remote.funnel()
        let appRows = try await allPages { [remote] in
            try await remote.applications(changedSince: appsSince, offset: $0, limit: $1)
        }
        let eventRows = try await allPages { [remote] in
            try await remote.events(changedSince: eventsSince, offset: $0, limit: $1)
        }
        let stats = try await statsRequest
        let funnel = try await funnelRequest

        do {
            try apply(eventRows)
            try apply(appRows)
            let encoder = JSONEncoder()
            state.statsJSON = try stats.map { try encoder.encode($0) }
            state.funnelJSON = try encoder.encode(funnel)
            state.applicationsCursor = max(state.applicationsCursor, appRows.map(\.syncUpdatedAt).max())
            state.eventsCursor = max(state.eventsCursor, eventRows.map(\.updatedAt).max())
            state.lastSyncedAt = now()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return try cached()
    }

    private func allPages<Row>(_ fetch: (Int, Int) async throws -> [Row]) async throws -> [Row] {
        var rows: [Row] = []
        while true {
            let page = try await fetch(rows.count, Self.pageSize)
            rows += page
            if page.count < Self.pageSize { return rows }
        }
    }

    private func apply(_ rows: [EventSyncRow]) throws {
        guard !rows.isEmpty else { return }
        let ids = rows.map(\.id)
        let existing = try context.fetch(FetchDescriptor<CachedEvent>(predicate: #Predicate { ids.contains($0.id) }))
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for row in rows {
            switch (byID[row.id], row.deletedAt) {
            case let (cached?, nil): cached.update(from: row)
            case (nil, nil):
                let new = CachedEvent(row)
                context.insert(new)
                byID[row.id] = new
            case let (cached?, _?):
                context.delete(cached)
                byID[row.id] = nil
            case (nil, _?): break
            }
        }
    }

    private func apply(_ rows: [ApplicationSyncRow]) throws {
        guard !rows.isEmpty else { return }
        let ids = rows.map(\.id)
        let existing = try context.fetch(
            FetchDescriptor<CachedApplication>(predicate: #Predicate { ids.contains($0.id) }))
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        var deleted: [UUID] = []
        for row in rows {
            switch (byID[row.id], row.deletedAt) {
            case let (cached?, nil): cached.update(from: row)
            case (nil, nil):
                let new = CachedApplication(row)
                context.insert(new)
                byID[row.id] = new
            case let (cached, _?):
                if let cached { context.delete(cached) }
                byID[row.id] = nil
                deleted.append(row.id)
            }
        }
        if !deleted.isEmpty {
            try context.delete(model: CachedEvent.self, where: #Predicate { deleted.contains($0.applicationID) })
        }
    }

    // MARK: Writes

    func logApplication(_ input: ApplicationInput) async throws {
        try await remote.logApplication(input)
    }

    func updateApplication(_ input: ApplicationInput) async throws {
        try await remote.updateApplication(input)
    }

    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {
        try await remote.logEvent(kind, for: applicationID, at: date)
    }

    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {
        try await remote.scheduleRound(type, at: date, for: applicationID)
    }

    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws {
        try await remote.updateEvent(eventID, at: date, roundType: roundType)
    }

    func deleteEvent(_ eventID: UUID) async throws {
        try await remote.deleteEvent(eventID)
    }

    func deleteApplication(_ applicationID: UUID) async throws {
        try await remote.deleteApplication(applicationID)
    }

    // MARK: Housekeeping

    func clear() throws {
        try wipe()
        try context.save()
    }

    private func wipe() throws {
        try context.delete(model: CachedApplication.self)
        try context.delete(model: CachedEvent.self)
        try context.delete(model: SyncState.self)
    }

    /// The single bookkeeping row, once the first sync has created it.
    private func existingState() throws -> SyncState? {
        try context.fetch(FetchDescriptor<SyncState>()).first
    }
}

private func max(_ a: Date?, _ b: Date?) -> Date? {
    switch (a, b) {
    case let (a?, b?): Swift.max(a, b)
    case let (a, nil): a
    case let (nil, b): b
    }
}
