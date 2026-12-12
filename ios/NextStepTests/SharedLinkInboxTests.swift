import Foundation
import Testing
@testable import NextStep

/// Each test gets its own key in the standard defaults, so they can't
/// touch real shared links or each other.
struct SharedLinkInboxTests {
    let inbox = SharedLinkInbox(suiteName: nil, key: "test.sharedLinks.\(UUID().uuidString)")

    @Test func linksComeOutOldestFirstAndOnlyOnce() {
        defer { inbox.removeAll() }
        #expect(inbox.isEmpty)
        inbox.add(URL(string: "https://jobs.example.com/1")!)
        inbox.add(URL(string: "https://jobs.example.com/2")!)
        #expect(!inbox.isEmpty)
        #expect(inbox.takeFirst()?.absoluteString == "https://jobs.example.com/1")
        #expect(inbox.takeFirst()?.absoluteString == "https://jobs.example.com/2")
        #expect(inbox.takeFirst() == nil)
        #expect(inbox.isEmpty)
    }

    @Test func sharingALinkAgainMovesItToTheEnd() {
        defer { inbox.removeAll() }
        inbox.add(URL(string: "https://jobs.example.com/1")!)
        inbox.add(URL(string: "https://jobs.example.com/2")!)
        inbox.add(URL(string: "https://jobs.example.com/1")!)
        #expect(inbox.takeFirst()?.absoluteString == "https://jobs.example.com/2")
        #expect(inbox.takeFirst()?.absoluteString == "https://jobs.example.com/1")
        #expect(inbox.takeFirst() == nil)
    }

    @Test func pastTheLimitTheOldestGo() {
        defer { inbox.removeAll() }
        for i in 1...(SharedLinkInbox.limit + 2) { inbox.add(URL(string: "https://jobs.example.com/\(i)")!) }
        #expect(inbox.takeFirst()?.absoluteString == "https://jobs.example.com/3")
    }

    @Test func findsTheWebLinkInSharedText() {
        #expect(SharedLinkInbox.firstWebLink(in: "Check out this job: https://jobs.lever.co/acme/123 — looks good")?
            .absoluteString == "https://jobs.lever.co/acme/123")
        #expect(SharedLinkInbox.firstWebLink(in: "Email me at jo@example.com") == nil)
        #expect(SharedLinkInbox.firstWebLink(in: "No link here") == nil)
    }
}

@MainActor
struct SharedLinkDraftTests {
    @Test func aSharedLinkStartsAFreshDraftThatReadsOnOpen() {
        var old = ApplicationDraft()
        old.roleTitle = "iOS Engineer"
        let drafts = ApplicationDraftStore(storage: InMemoryDraftStorage(old))
        let oldID = drafts.draft.id

        drafts.start(from: URL(string: "https://jobs.example.com/1")!)

        #expect(drafts.draft.jobUrl == "https://jobs.example.com/1")
        #expect(drafts.draft.roleTitle.isEmpty)
        #expect(drafts.draft.id != oldID)
        #expect(drafts.readsLinkOnOpen)
    }
}
