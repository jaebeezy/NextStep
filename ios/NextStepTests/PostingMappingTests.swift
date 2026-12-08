import Foundation
import Testing
@testable import NextStep

struct PostingMappingTests {
    @Test(arguments: [
        ("Senior iOS Engineer", "Senior"),
        ("Sr. Software Engineer", "Senior"),
        ("Staff Engineer, Payments", "Staff"),
        ("Senior Staff Engineer", "Senior Staff"),
        ("Principal Product Manager", "Principal"),
        ("Software Engineer II", "Level II"),
        ("Software Engineer III, Infra", "Level III"),
        ("Software Engineering Intern (Summer 2027)", "Intern"),
        ("New Grad Software Engineer", "New grad"),
        ("Associate Product Manager", "Associate"),
        ("Junior Designer", "Junior"),
        ("Tech Lead, Mobile", "Lead"),
    ])
    func levelFromTitle(title: String, level: String) {
        #expect(PostingMapping.level(fromTitle: title) == level)
    }

    @Test(arguments: ["Software Engineer", "Interaction Designer", "Account Executive, Media & Entertainment",
                      "Leadership Coach", "Internal Tools Engineer"])
    func titlesWithoutALevel(title: String) {
        #expect(PostingMapping.level(fromTitle: title) == nil)
    }

    @Test func sourceFromTheLinksHost() {
        func source(_ link: String) -> JobSource? { PostingMapping.source(for: URL(string: link)!) }
        #expect(source("https://www.linkedin.com/jobs/view/123") == .linkedin)
        #expect(source("https://www.indeed.com/viewjob?jk=abc") == .indeed)
        #expect(source("https://wellfound.com/jobs/123") == .jobBoard)
        #expect(source("https://jobs.lever.co/spotify/abc") == .companySite)
        #expect(source("https://careers.example.com/job/1") == .companySite)
        // A domain that merely ends in the same letters isn't LinkedIn.
        #expect(source("https://notlinkedin.com/jobs") == .companySite)
    }

    @Test func workModeWords() {
        #expect(PostingMapping.workMode(from: "Remote") == .remote)
        #expect(PostingMapping.workMode(from: "TELECOMMUTE") == .remote)
        #expect(PostingMapping.workMode(from: "Hybrid") == .hybrid)
        #expect(PostingMapping.workMode(from: "OnSite") == .onsite)
        #expect(PostingMapping.workMode(from: "on-site") == .onsite)
        #expect(PostingMapping.workMode(from: "unspecified") == nil)
    }

    @Test func salaryPeriodWords() {
        #expect(PostingMapping.salaryPeriod(from: "per-year-salary") == .year)
        #expect(PostingMapping.salaryPeriod(from: "1 YEAR") == .year)
        #expect(PostingMapping.salaryPeriod(from: "per-hour-wage") == .hour)
        #expect(PostingMapping.salaryPeriod(from: "MONTH") == .month)
        #expect(PostingMapping.salaryPeriod(from: "one-time") == nil)
        #expect(PostingMapping.impliedPeriod(forAmount: 45) == .hour)
        #expect(PostingMapping.impliedPeriod(forAmount: 120_000) == .year)
    }

    @Test func cleansPageText() {
        #expect(PostingMapping.cleaned("  Media &amp; Entertainment\n ") == "Media & Entertainment")
        #expect(PostingMapping.cleaned("Rock &#39;n&#x27; Roll") == "Rock 'n' Roll")
        #expect(PostingMapping.cleaned("   ") == nil)
        #expect(PostingMapping.cleaned(nil) == nil)
    }

    // MARK: Filling the draft

    private let lever = URL(string: "https://jobs.lever.co/spotify/abc")!
    private var posting: PostingDetails {
        PostingDetails(roleTitle: "Senior Accounting Analyst", companyName: "Spotify", location: "New York, NY",
                       workMode: .hybrid, salaryMin: 75_645, salaryMax: 94_556,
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

    @Test func anEmptyPostingStillSetsFoundVia() {
        let linkedIn = URL(string: "https://www.linkedin.com/jobs/view/123")!
        let (draft, filled) = ApplicationDraft().filling(with: PostingDetails(), from: linkedIn)
        #expect(draft.source == .linkedin)
        #expect(draft.jobUrl == linkedIn.absoluteString)
        #expect(draft.roleTitle.isEmpty)
        #expect(filled == 1)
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

    @Test func mergingKeepsTheFirstAndFillsBlanks() {
        let api = PostingDetails(roleTitle: "From API", workMode: .hybrid, salaryMin: 1, salaryMax: 2)
        let page = PostingDetails(roleTitle: "From page", companyName: "Acme", salaryMin: 5, salaryMax: 6,
                                  salaryCurrency: "EUR")
        let merged = api.merging(page)
        #expect(merged.roleTitle == "From API")
        #expect(merged.companyName == "Acme")
        #expect(merged.salaryMin == 1)
        #expect(merged.salaryCurrency == nil)  // the salary comes whole from one source
    }
}
