import Foundation
import Testing
@testable import NextStep

@MainActor
struct ApplicationDraftStoreTests {
    func filledDraft() -> ApplicationDraft {
        var draft = ApplicationDraft()
        draft.roleTitle = "iOS Engineer"
        draft.companyName = "Northwind"
        draft.appliedAt = date("2026-12-01")
        draft.level = "Senior"
        draft.location = "New York, NY"
        draft.workMode = .hybrid
        draft.source = .referral
        draft.salaryMin = "150000"
        draft.salaryMax = "180,000"
        draft.salaryCurrency = "EUR"
        draft.salaryPeriod = .month
        draft.jobUrl = "https://example.com/jobs/1"
        draft.notes = "Met the team at a meetup."
        return draft
    }

    @Test func aDraftSurvivesJSONWithEveryField() throws {
        let draft = filledDraft()
        let data = try JSONEncoder().encode(draft)
        #expect(try JSONDecoder().decode(ApplicationDraft.self, from: data) == draft)
    }

    @Test func eachChangeIsKeptForTheNextLaunch() {
        let storage = InMemoryDraftStorage()
        let store = ApplicationDraftStore(storage: storage)
        store.draft.roleTitle = "iOS Engineer"
        store.draft.companyName = "Northwind"

        // As if the app were ended and launched again.
        let relaunched = ApplicationDraftStore(storage: storage)
        #expect(relaunched.draft == store.draft)
        // Same id, so saving it again can't log the application twice.
        #expect(relaunched.draft.id == store.draft.id)
    }

    @Test func aDraftWithNothingInItIsNotKept() {
        var dateOnly = ApplicationDraft()
        dateOnly.appliedAt = date("2026-11-01")
        let storage = InMemoryDraftStorage(dateOnly)
        let store = ApplicationDraftStore(storage: storage)
        #expect(store.draft.appliedAt != dateOnly.appliedAt)
        #expect(storage.saved == nil)

        store.draft.appliedAt = date("2026-11-02")
        #expect(storage.saved == nil)
    }

    @Test func erasingEverythingRemovesTheSavedDraft() {
        let storage = InMemoryDraftStorage()
        let store = ApplicationDraftStore(storage: storage)
        store.draft.roleTitle = "iOS Engineer"
        #expect(storage.saved != nil)
        store.draft.roleTitle = "  "
        #expect(storage.saved == nil)
    }

    @Test func discardStartsAFreshDraft() {
        let storage = InMemoryDraftStorage(filledDraft())
        let store = ApplicationDraftStore(storage: storage)
        let oldID = store.draft.id
        store.discard()
        #expect(!store.draft.hasContent)
        #expect(store.draft.id != oldID)
        #expect(storage.saved == nil)
    }

    @Test func userDefaultsKeepsTheDraft() throws {
        let suite = "ApplicationDraftStoreTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let draft = filledDraft()   // one draft: each call makes a new id
        let storage = UserDefaultsDraftStorage(defaults: defaults)
        #expect(storage.load() == nil)
        storage.save(draft)
        #expect(UserDefaultsDraftStorage(defaults: defaults).load() == draft)
        storage.remove()
        #expect(storage.load() == nil)
    }

    @Test func somethingUnreadableIsNoDraft() throws {
        let suite = "ApplicationDraftStoreTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: "addApplicationDraft")
        #expect(UserDefaultsDraftStorage(defaults: defaults).load() == nil)
    }
}
