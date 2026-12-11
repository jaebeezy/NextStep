import Foundation
import Testing
@testable import NextStep

struct PostingMappingTests {
    @Test func cleansPageText() {
        #expect(PostingMapping.cleaned("  Media &amp; Entertainment\n ") == "Media & Entertainment")
        #expect(PostingMapping.cleaned("Rock &#39;n&#x27; Roll") == "Rock 'n' Roll")
        #expect(PostingMapping.cleaned("   ") == nil)
        #expect(PostingMapping.cleaned(nil) == nil)
    }

    // MARK: Filling the draft

    private let lever = URL(string: "https://jobs.lever.co/spotify/abc")!
    private var posting: PostingDetails {
        PostingDetails(roleTitle: "Senior Accounting Analyst", level: "Senior", companyName: "Spotify",
                       location: "New York, NY", workMode: .hybrid, source: .companySite,
                       salaryMin: 75_645, salaryMax: 94_556,
                       salaryCurrency: "usd", salaryPeriod: .year)
    }

    @Test func fillsAnEmptyDraft() {
        let (draft, filled) = ApplicationDraft().filling(with: posting, from: lever)
        #expect(draft.roleTitle == "Senior Accounting Analyst")
        #expect(draft.companyName == "Spotify")
        #expect(draft.level == "Senior")
        #expect(draft.location == "New York, NY")
        #expect(draft.workMode == .hybrid)
        #expect(draft.source == .companySite)
        #expect(draft.salaryMin == "75645")
        #expect(draft.salaryMax == "94556")
        #expect(draft.salaryCurrency == "USD")
        #expect(draft.salaryPeriod == .year)
        #expect(draft.jobUrl == lever.absoluteString)
        #expect(filled == 7)  // title, company, level, location, work mode, found via, salary
        #expect(draft.issues.isEmpty)
    }

    @Test func keepsWhatWasAlreadyTyped() {
        var typed = ApplicationDraft()
        typed.companyName = "Spotify AB"
        typed.workMode = .remote
        typed.salaryMax = "100000"
        let (draft, filled) = typed.filling(with: posting, from: lever)
        #expect(draft.companyName == "Spotify AB")
        #expect(draft.workMode == .remote)
        // A partly typed salary is left alone, posting's minimum included.
        #expect(draft.salaryMin.isEmpty)
        #expect(draft.salaryMax == "100000")
        #expect(draft.roleTitle == "Senior Accounting Analyst")
        #expect(filled == 4)  // title, level, location, found via
    }

    @Test func aCurrencyTheFormDoesntOfferIsLeftAlone() {
        var details = posting
        details.salaryCurrency = "CHF"
        let (draft, _) = ApplicationDraft().filling(with: details, from: lever)
        #expect(draft.salaryCurrency == "USD")
        #expect(draft.salaryMin == "75645")
    }

    @Test func anEmptyPostingFillsNothingButTheLink() {
        let (draft, filled) = ApplicationDraft().filling(with: PostingDetails(), from: lever)
        #expect(draft.source == nil)
        #expect(draft.level.isEmpty)
        #expect(draft.jobUrl == lever.absoluteString)
        #expect(filled == 0)
    }

    // MARK: Changes for review

    /// A saved application, as the Edit form opens it.
    private var saved: ApplicationDraft {
        var draft = ApplicationDraft()
        draft.roleTitle = "senior accounting analyst"  // same as the posting, apart from case
        draft.companyName = "Spotify AB"
        draft.location = "Remote"
        draft.source = .linkedin
        draft.salaryMin = "80000"
        draft.salaryMax = "90000"
        return draft
    }

    @Test func changesListNewValuesAndWhatTheyReplace() {
        let changes = saved.changes(from: posting, url: lever)
        let byField = Dictionary(uniqueKeysWithValues: changes.map { ($0.field, $0) })

        #expect(byField[.roleTitle] == nil)  // already matches
        #expect(byField[.companyName] == PostingChange(field: .companyName, current: "Spotify AB", proposed: "Spotify"))
        #expect(byField[.level] == PostingChange(field: .level, current: nil, proposed: "Senior"))
        #expect(byField[.location]?.current == "Remote")
        #expect(byField[.workMode] == PostingChange(field: .workMode, current: nil, proposed: "Hybrid"))
        #expect(byField[.source] == PostingChange(field: .source, current: "LinkedIn", proposed: "Company site"))
        #expect(byField[.salary] == PostingChange(field: .salary, current: "80000–90000 USD /yr",
                                                  proposed: "75645–94556 USD /yr"))
        #expect(changes.filter(\.replacesValue).map(\.field) == [.companyName, .location, .source, .salary])
    }

    @Test func applyingReplacesOnlyTheChosenFields() {
        let draft = saved.applying([.companyName, .salary, .workMode], from: posting, url: lever)
        #expect(draft.companyName == "Spotify")
        #expect(draft.salaryMin == "75645")
        #expect(draft.salaryMax == "94556")
        #expect(draft.workMode == .hybrid)
        // Not chosen, so kept.
        #expect(draft.location == "Remote")
        #expect(draft.source == .linkedin)
        #expect(draft.level.isEmpty)
    }

    @Test func aDraftThatMatchesThePostingHasNoChanges() {
        let matching = ApplicationDraft().applying(Set(PostingChange.Field.allCases), from: posting, url: lever)
        #expect(matching.changes(from: posting, url: lever).isEmpty)
    }
}
