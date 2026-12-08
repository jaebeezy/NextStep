import Foundation
import SwiftData

// The on-device copy of the server's data. These persistence types never
// leave the data layer: `CachedApplicationRepository` maps them to the
// domain structs the rest of the app uses. Enums are stored as raw strings
// so a new server value can't break the store.

@Model
final class CachedApplication {
    @Attribute(.unique) var id: UUID
    var companyName: String
    var roleTitle: String
    var level: String?
    var sourceRaw: String?
    var statusRaw: String
    var appliedAt: Date?
    var firstResponseAt: Date?
    var daysToResponse: Double?
    var lastEventAt: Date?
    var location: String?
    var workModeRaw: String?
    var salaryMin: Int?
    var salaryMax: Int?
    var salaryCurrency: String
    var salaryPeriodRaw: String
    var jobUrl: String?
    var notes: String?
    var createdAt: Date
    var ghostAfterDays: Int
    var syncUpdatedAt: Date

    init(_ row: ApplicationSyncRow) {
        id = row.id
        companyName = ""
        roleTitle = ""
        statusRaw = ""
        salaryCurrency = ""
        salaryPeriodRaw = ""
        createdAt = row.createdAt
        ghostAfterDays = row.ghostAfterDays
        syncUpdatedAt = row.syncUpdatedAt
        update(from: row)
    }

    func update(from row: ApplicationSyncRow) {
        companyName = row.companyName ?? ""
        roleTitle = row.roleTitle
        level = row.level
        sourceRaw = row.source?.rawValue
        statusRaw = row.status.rawValue
        appliedAt = row.appliedAt
        firstResponseAt = row.firstResponseAt
        daysToResponse = row.daysToResponse
        lastEventAt = row.lastEventAt
        location = row.location
        workModeRaw = row.workMode?.rawValue
        salaryMin = row.salaryMin
        salaryMax = row.salaryMax
        salaryCurrency = row.salaryCurrency
        salaryPeriodRaw = row.salaryPeriod.rawValue
        jobUrl = row.jobUrl
        notes = row.notes
        createdAt = row.createdAt
        ghostAfterDays = row.ghostAfterDays
        syncUpdatedAt = row.syncUpdatedAt
    }

    /// The domain value, with ghosting worked out for `now`.
    func summary(now: Date) -> ApplicationSummary {
        let status = ApplicationStatus(rawValue: statusRaw) ?? .saved
        return ApplicationSummary(
            id: id,
            companyName: companyName,
            roleTitle: roleTitle,
            level: level,
            source: sourceRaw.flatMap(JobSource.init(rawValue:)),
            status: status,
            displayStatus: ApplicationRules.displayStatus(
                status: status, firstResponseAt: firstResponseAt, lastEventAt: lastEventAt,
                createdAt: createdAt, ghostAfterDays: ghostAfterDays, now: now),
            appliedAt: appliedAt,
            firstResponseAt: firstResponseAt,
            daysToResponse: daysToResponse,
            lastEventAt: lastEventAt,
            location: location,
            workMode: workModeRaw.flatMap(WorkMode.init(rawValue:)),
            salaryMin: salaryMin,
            salaryMax: salaryMax,
            salaryCurrency: salaryCurrency,
            salaryPeriod: SalaryPeriod(rawValue: salaryPeriodRaw) ?? .year,
            jobUrl: jobUrl,
            notes: notes,
            createdAt: createdAt)
    }
}

@Model
final class CachedEvent {
    @Attribute(.unique) var id: UUID
    var applicationID: UUID
    var kindRaw: String
    var occurredAt: Date
    var note: String?
    var roundTypeRaw: String?

    init(_ row: EventSyncRow) {
        id = row.id
        applicationID = row.applicationId
        kindRaw = row.kind.rawValue
        occurredAt = row.occurredAt
        note = row.note
        roundTypeRaw = row.roundType?.rawValue
    }

    func update(from row: EventSyncRow) {
        applicationID = row.applicationId
        kindRaw = row.kind.rawValue
        occurredAt = row.occurredAt
        note = row.note
        roundTypeRaw = row.roundType?.rawValue
    }

    var timelineEvent: TimelineEvent? {
        EventKind(rawValue: kindRaw).map {
            TimelineEvent(id: id, kind: $0, occurredAt: occurredAt, note: note,
                          roundType: roundTypeRaw.flatMap(RoundType.init(rawValue:)))
        }
    }
}

/// Bookkeeping for the sync: whose data this is, how far it has synced, and
/// the latest analytics (small, so kept as JSON).
@Model
final class SyncState {
    var ownerID: UUID?
    /// Largest server change time seen so far; never the device clock.
    var applicationsCursor: Date?
    var eventsCursor: Date?
    var lastSyncedAt: Date?
    var statsJSON: Data?
    var funnelJSON: Data?
    /// Which version of the event fields the cached events were synced with;
    /// nil in stores from before this existed (version 1).
    var eventsFormat: Int?

    /// 2: events carry their interview round's type.
    static let currentEventsFormat = 2

    init() { eventsFormat = Self.currentEventsFormat }
}

/// The app's SwiftData store.
enum AppDataStore {
    static let schema = Schema([CachedApplication.self, CachedEvent.self, SyncState.self])

    /// The on-disk store the app uses.
    static let shared: ModelContainer = {
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            // The cache can always be rebuilt from the server, so fall back to memory.
            return inMemory()
        }
    }()

    /// A throwaway store, for tests and previews.
    static func inMemory() -> ModelContainer {
        // An in-memory store with a fixed schema can't fail to open.
        try! ModelContainer(for: schema,
                            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
