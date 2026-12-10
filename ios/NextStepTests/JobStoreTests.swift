import Foundation
import Testing
@testable import NextStep

/// `JobStore` against a mock repository: no database, no network.
@MainActor
struct JobStoreTests {
    let repository = MockApplicationRepository()
    var clock = date("2026-12-08")

    func makeStore() -> JobStore {
        JobStore(repository: repository, now: { [clock] in clock })
    }

    func snapshot(_ companies: [String], syncedAt: Date? = nil) -> ApplicationSnapshot {
        ApplicationSnapshot(applications: companies.map { makeApplication(company: $0) },
                            lastSyncedAt: syncedAt)
    }

    @Test func loadShowsTheCacheBeforeTheSyncFinishes() async {
        let store = makeStore()
        repository.cachedSnapshot = snapshot(["Cached"])
        repository.syncResult = .success(snapshot(["Fresh"], syncedAt: clock))
        var seenDuringSync: [String] = []
        repository.onSync = { seenDuringSync = store.applications.map(\.companyName) }

        await store.load()

        #expect(seenDuringSync == ["Cached"])
        #expect(store.applications.map(\.companyName) == ["Fresh"])
        #expect(store.hasLoaded)
    }

    @Test func freshDataSkipsTheSync() async {
        repository.cachedSnapshot = snapshot(["Cached"], syncedAt: clock.addingTimeInterval(-10))
        let store = makeStore()

        await store.load()

        #expect(repository.syncCount == 0)
        #expect(store.hasLoaded)
    }

    @Test func staleDataSyncs() async {
        repository.cachedSnapshot = snapshot(["Cached"], syncedAt: clock.addingTimeInterval(-JobStore.freshness - 1))
        let store = makeStore()

        await store.load()

        #expect(repository.syncCount == 1)
    }

    @Test func forceAlwaysSyncs() async {
        repository.syncResult = .success(snapshot([], syncedAt: clock))
        let store = makeStore()
        await store.refresh()
        await store.refresh()
        #expect(repository.syncCount == 1)

        await store.refresh(force: true)
        #expect(repository.syncCount == 2)
    }

    @Test func aFailedSyncKeepsTheCachedData() async {
        repository.cachedSnapshot = snapshot(["Cached"])
        repository.syncResult = .failure(TestError(message: "Offline"))
        let store = makeStore()

        await store.load()

        #expect(store.applications.map(\.companyName) == ["Cached"])
        #expect(store.errorMessage == "Offline")
        #expect(store.hasLoaded)
    }

    @Test func writesForwardTheInputThenSync() async throws {
        repository.syncResult = .success(snapshot(["Acme"], syncedAt: clock))
        let store = makeStore()
        let input = ApplicationDraft().input

        try await store.logApplication(input)

        #expect(repository.calls == ["logApplication"])
        #expect(repository.inputs == [input])
        #expect(repository.syncCount == 1)
        #expect(store.applications.map(\.companyName) == ["Acme"])
    }

    @Test func editingAndDeletingStepsSyncAfterEach() async throws {
        let store = makeStore()

        try await store.updateEvent(UUID(), at: clock)
        try await store.deleteEvent(UUID())

        #expect(repository.calls == ["updateEvent", "deleteEvent"])
        #expect(repository.syncCount == 2)
    }

    @Test func deletingAnApplicationSyncsAfterward() async throws {
        let store = makeStore()

        try await store.deleteApplication(UUID())

        #expect(repository.calls == ["deleteApplication"])
        #expect(repository.syncCount == 1)
    }

    @Test func eventsComeFromTheSnapshot() async {
        let id = UUID()
        let event = TimelineEvent(id: UUID(), kind: .applied, occurredAt: clock, note: nil)
        repository.syncResult = .success(ApplicationSnapshot(events: [id: [event]], lastSyncedAt: clock))
        let store = makeStore()

        await store.refresh()

        #expect(store.events(for: id) == [event])
        #expect(store.events(for: UUID()).isEmpty)
    }

    @Test func clearingForgetsEverythingOnScreenAndOnTheDevice() async throws {
        let store = makeStore()
        repository.syncResult = .success(snapshot(["Acme"], syncedAt: clock))
        await store.load()
        #expect(!store.applications.isEmpty && store.hasLoaded)

        try store.clear()
        #expect(store.applications.isEmpty && store.stats == nil && store.lastSyncedAt == nil)
        #expect(!store.hasLoaded)
        #expect(repository.calls.last == "clear")
    }
}
