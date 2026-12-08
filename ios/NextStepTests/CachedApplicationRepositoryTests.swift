import Foundation
import SwiftData
import Testing
@testable import NextStep

/// The real cached repository against an in-memory SwiftData store and a
/// fake server, so every sync rule is checked without the network.
@MainActor
struct CachedApplicationRepositoryTests {
    let remote = MockApplicationRemote()
    let container = AppDataStore.inMemory()
    let clock = date("2026-12-08")

    func makeRepository() -> CachedApplicationRepository {
        CachedApplicationRepository(remote: remote, container: container, now: { [clock] in clock })
    }

    @Test func emptyUntilTheFirstSync() throws {
        #expect(try makeRepository().cached() == .empty)
    }

    @Test func firstSyncPullsEverything() async throws {
        let app = makeSyncRow(company: "Acme")
        remote.applicationRows = [app]
        remote.eventRows = [makeEventRow(applicationID: app.id)]
        remote.funnelLinks = [FunnelLink(source: "Applied", target: "Awaiting reply", value: 1)]

        let snapshot = try await makeRepository().sync()

        #expect(remote.applicationRequests.first?.since == nil)
        #expect(remote.eventRequests.first?.since == nil)
        #expect(snapshot.applications.map(\.companyName) == ["Acme"])
        #expect(snapshot.events[app.id]?.map(\.kind) == [.applied])
        #expect(snapshot.funnel.count == 1)
        #expect(snapshot.lastSyncedAt == clock)
    }

    @Test func anInterviewKeepsItsTypeInTheCache() async throws {
        let app = makeSyncRow(company: "Acme")
        var interview = makeEventRow(applicationID: app.id, kind: .roundScheduled)
        interview.roundType = .technical
        remote.applicationRows = [app]
        remote.eventRows = [interview]
        _ = try await makeRepository().sync()

        // Read back by a fresh repository, so it comes from the store.
        let snapshot = try makeRepository().cached()

        #expect(snapshot.events[app.id]?.first?.roundType == .technical)
    }

    @Test func aStoreFromBeforeInterviewTypesDownloadsEveryEventOnce() async throws {
        remote.eventRows = [makeEventRow(applicationID: UUID(), changedAt: date("2026-12-05"))]
        let repository = makeRepository()
        _ = try await repository.sync()
        // Make the store look like one written by the previous version.
        let context = ModelContext(container)
        let state = try #require(try context.fetch(FetchDescriptor<SyncState>()).first)
        state.eventsFormat = nil
        try context.save()

        _ = try await repository.sync()
        _ = try await repository.sync()

        let sinces = remote.eventRequests.map(\.since)
        #expect(sinces.count == 3)
        #expect(sinces[1] == nil)
        #expect(sinces[2] != nil)
    }

    @Test func laterSyncsAskOnlyForChangesSinceTheCursor() async throws {
        let changed = date("2026-12-05")
        remote.applicationRows = [makeSyncRow(changedAt: date("2026-12-01")), makeSyncRow(changedAt: changed)]
        let repository = makeRepository()
        _ = try await repository.sync()

        _ = try await repository.sync()

        let since = try #require(remote.applicationRequests.last?.since)
        #expect(since == changed.addingTimeInterval(-CachedApplicationRepository.overlap))
    }

    @Test func aChangedRowReplacesTheCachedOne() async throws {
        let id = UUID()
        remote.applicationRows = [makeSyncRow(id: id, status: .applied)]
        let repository = makeRepository()
        _ = try await repository.sync()

        remote.applicationRows = [makeSyncRow(id: id, status: .interviewing, changedAt: date("2026-12-06"))]
        let snapshot = try await repository.sync()

        #expect(snapshot.applications.count == 1)
        #expect(snapshot.applications.first?.status == .interviewing)
    }

    @Test func aDeletedRowRemovesTheApplicationAndItsTimeline() async throws {
        let id = UUID()
        remote.applicationRows = [makeSyncRow(id: id), makeSyncRow(company: "Keep")]
        remote.eventRows = [makeEventRow(applicationID: id)]
        let repository = makeRepository()
        _ = try await repository.sync()

        remote.applicationRows = [makeSyncRow(id: id, deletedAt: date("2026-12-06"), changedAt: date("2026-12-06"))]
        let snapshot = try await repository.sync()

        #expect(snapshot.applications.map(\.companyName) == ["Keep"])
        #expect(snapshot.events[id] == nil)
    }

    @Test func aDeletedEventLeavesTheTimeline() async throws {
        let app = makeSyncRow()
        let note = makeEventRow(applicationID: app.id, kind: .note, occurredAt: date("2026-12-03"))
        remote.applicationRows = [app]
        remote.eventRows = [makeEventRow(applicationID: app.id), note]
        let repository = makeRepository()
        _ = try await repository.sync()

        remote.eventRows = [makeEventRow(id: note.id, applicationID: app.id, kind: .note,
                                         deletedAt: date("2026-12-06"), changedAt: date("2026-12-06"))]
        let snapshot = try await repository.sync()

        #expect(snapshot.events[app.id]?.map(\.kind) == [.applied])
    }

    @Test func pagesUntilAShortPage() async throws {
        let total = CachedApplicationRepository.pageSize * 2 + 3
        remote.applicationRows = (0..<total).map { i in
            makeSyncRow(changedAt: date("2026-12-01").addingTimeInterval(Double(i)))
        }

        let snapshot = try await makeRepository().sync()

        #expect(snapshot.applications.count == total)
        #expect(remote.applicationRequests.map(\.offset) == [0, 500, 1000])
    }

    @Test func aFailedSyncKeepsTheCacheAndCursor() async throws {
        remote.applicationRows = [makeSyncRow(company: "Acme", changedAt: date("2026-12-02"))]
        let repository = makeRepository()
        let before = try await repository.sync()

        remote.applicationRows.append(makeSyncRow(company: "New", changedAt: date("2026-12-07")))
        remote.readError = TestError()
        await #expect(throws: TestError.self) { try await repository.sync() }

        #expect(try repository.cached() == before)
        remote.readError = nil
        _ = try await repository.sync()
        #expect(remote.applicationRequests.last?.since
                == date("2026-12-02").addingTimeInterval(-CachedApplicationRepository.overlap))
    }

    @Test func anotherAccountNeverSeesTheCache() async throws {
        remote.applicationRows = [makeSyncRow(company: "Mine")]
        let repository = makeRepository()
        _ = try await repository.sync()

        remote.currentUserID = UUID()
        #expect(try repository.cached().applications.isEmpty)

        remote.applicationRows = [makeSyncRow(company: "Theirs")]
        let snapshot = try await repository.sync()
        #expect(snapshot.applications.map(\.companyName) == ["Theirs"])
        #expect(remote.applicationRequests.last?.since == nil)
    }

    @Test func syncNeedsASignedInUser() async throws {
        remote.currentUserID = nil
        await #expect(throws: CachedApplicationRepository.SyncError.self) { try await makeRepository().sync() }
    }

    @Test func theCacheOutlivesTheRepository() async throws {
        remote.applicationRows = [makeSyncRow(company: "Acme")]
        remote.stats = DashboardStats(totalApplied: 1, activePipeline: 1, responseRate: nil,
                                      positiveResponseRate: nil, medianDaysToResponse: nil,
                                      interviewRate: 0, offerRate: 0, ghosted: 0)
        _ = try await makeRepository().sync()

        // A new launch: a fresh repository over the same store.
        let snapshot = try makeRepository().cached()
        #expect(snapshot.applications.map(\.companyName) == ["Acme"])
        #expect(snapshot.stats?.totalApplied == 1)
        #expect(snapshot.lastSyncedAt == clock)
    }

    @Test func ghostingIsWorkedOutWhenRead() async throws {
        remote.applicationRows = [makeSyncRow(appliedAt: date("2026-11-01"))]   // 37 days before the clock
        let snapshot = try await makeRepository().sync()
        #expect(snapshot.applications.first?.status == .applied)
        #expect(snapshot.applications.first?.displayStatus == .ghosted)
    }

    @Test func clearEmptiesTheDevice() async throws {
        remote.applicationRows = [makeSyncRow()]
        let repository = makeRepository()
        _ = try await repository.sync()

        try repository.clear()

        #expect(try repository.cached() == .empty)
        _ = try await repository.sync()
        #expect(remote.applicationRequests.last?.since == nil)
    }

    @Test func writesGoToTheServer() async throws {
        let repository = makeRepository()
        let input = ApplicationDraft().input
        try await repository.logApplication(input)
        try await repository.logEvent(.response, for: UUID(), at: clock)
        #expect(remote.writes == ["logApplication", "logEvent response"])
        #expect(remote.loggedInputs == [input])
    }
}
