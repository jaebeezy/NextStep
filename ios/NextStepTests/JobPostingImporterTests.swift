import Foundation
import Testing
@testable import NextStep

// MARK: Page text

struct PostingTextTests {
    private let url = URL(string: "https://jobs.example.com/1")!

    @Test func cleansThePageAndDropsItsFurniture() {
        let page = PageText(title: "iOS Engineer – Acme", text: """
            Skip to main content
            Sign in
            iOS   Engineer
            Acme · San Francisco, CA

            Apply now
            iOS Engineer
            Accept all
            """, finalURL: url)
        #expect(PostingText.source(of: page).lines == ["iOS Engineer – Acme", "iOS Engineer", "Acme · San Francisco, CA"])
    }

    @Test func keepsThePostingsSchemaDataWithoutItsDescription() {
        let jsonLD = """
            {"@context": "https://schema.org", "@graph": [
              {"@type": "Organization", "name": "Acme"},
              {"@type": "JobPosting", "title": "iOS Engineer", "description": "<p>Very long…</p>",
               "hiringOrganization": {"@type": "Organization", "name": "Acme", "logo": "https://acme.com/logo.png"},
               "baseSalary": {"currency": "USD", "value": {"minValue": 150000, "maxValue": 180000, "unitText": "YEAR"}}}]}
            """
        let line = PostingText.compactJobPosting(fromJSON: jsonLD)
        #expect(line?.hasPrefix("JobPosting data: ") == true)
        #expect(line?.contains("150000") == true)
        #expect(line?.contains("Very long") == false)
        #expect(line?.contains("logo") == false)
        #expect(PostingText.compactJobPosting(fromJSON: #"{"@type": "Organization", "name": "Acme"}"#) == nil)
        #expect(PostingText.compactJobPosting(fromJSON: "not json") == nil)
    }

    @Test func trimmingKeepsTheTopAndThePayFromFurtherDown() {
        let lines = ["Senior iOS Engineer", "Acme", "Remote, US"]
            + (1...50).map { "About us paragraph \($0) with plenty of words in it." }
            + ["The base salary range is $150,000 – $180,000 per year."]
        let text = PostingText.trimmed(lines, toCharacters: 300)
        #expect(text.count <= 300)
        #expect(text.hasPrefix("Senior iOS Engineer\nAcme\nRemote, US"))
        #expect(text.hasSuffix("$150,000 – $180,000 per year."))
    }

    @Test func trimmingKeepsPageOrder() {
        let text = PostingText.trimmed(["Title", "Pay: $40/hr", "Details"], toCharacters: 1_000)
        #expect(text == "Title\nPay: $40/hr\nDetails")
    }

    @Test func spotsLinesAboutPay() {
        #expect(PostingText.isAboutPay("Compensation: competitive"))
        #expect(PostingText.isAboutPay("$45 – $60"))
        #expect(PostingText.isAboutPay("€55.000 brutto"))
        #expect(!PostingText.isAboutPay("We're a remote-first team"))
        #expect(!PostingText.isAboutPay("Founded in 2015"))
    }
}

// MARK: Checking the model's answer

struct PostingExtractionTests {
    private let page = PostingText.searchable("""
        Senior iOS Engineer
        Acme Robotics
        San Francisco, CA (Hybrid)
        The pay range for this role is $150K – $180K per year.
        """)

    @Test func keepsWhatThePageSays() {
        let answer = ModelPosting(roleTitle: "Senior iOS Engineer", level: "Senior", companyName: "Acme Robotics",
                                  location: "San Francisco, CA", workMode: .hybrid, source: .companySite,
                                  salaryMin: 150_000, salaryMax: 180_000, salaryCurrency: "usd", salaryPeriod: .year)
        let details = PostingExtraction.details(from: answer, searchText: page)
        #expect(details == PostingDetails(roleTitle: "Senior iOS Engineer", level: "Senior",
                                          companyName: "Acme Robotics", location: "San Francisco, CA",
                                          workMode: .hybrid, source: .companySite,
                                          salaryMin: 150_000, salaryMax: 180_000, salaryCurrency: "USD",
                                          salaryPeriod: .year))
    }

    @Test func dropsWhatThePageDoesntSay() {
        let answer = ModelPosting(roleTitle: "Staff iOS Engineer", companyName: "Acme Robotics",
                                  location: "New York, NY", salaryMin: 200_000, salaryMax: 250_000)
        let details = PostingExtraction.details(from: answer, searchText: page)
        #expect(details.roleTitle == nil)
        #expect(details.companyName == "Acme Robotics")
        #expect(details.location == nil)
        #expect(details.salaryMin == nil && details.salaryMax == nil)
    }

    @Test func fixesPayCopiedInThousands() {
        let details = PostingExtraction.details(
            from: ModelPosting(salaryMin: 150, salaryMax: 180, salaryPeriod: .year), searchText: page)
        #expect(details.salaryMin == 150_000)
        #expect(details.salaryMax == 180_000)
        #expect(details.salaryPeriod == .year)
    }

    @Test func hourlyPayWithCentsStillMatches() {
        let text = PostingText.searchable("Pay: $45.50 - $60.25 an hour")
        let details = PostingExtraction.details(
            from: ModelPosting(salaryMin: 45, salaryMax: 60, salaryPeriod: .hour), searchText: text)
        #expect(details.salaryMin == 45)
        #expect(details.salaryMax == 60)
    }

    @Test func aBackwardsRangeIsTurnedAround() {
        let details = PostingExtraction.details(
            from: ModelPosting(salaryMin: 180_000, salaryMax: 150_000), searchText: page)
        #expect(details.salaryMin == 150_000)
        #expect(details.salaryMax == 180_000)
    }

    @Test func aPageThatIsntAPostingGivesNothing() {
        let answer = ModelPosting(isJobPosting: false, roleTitle: "Senior iOS Engineer")
        #expect(PostingExtraction.details(from: answer, searchText: page).isEmpty)
    }

    @Test func readsAmountsHoweverTheyreWritten() {
        let amounts = PostingExtraction.amounts(in: "$150,000 or 150000 or $150k or 1.2M or 45.50")
        #expect(amounts.isSuperset(of: [150_000, 1_200_000, 46]))
    }
}

// MARK: The importer

struct JobPostingImporterTests {
    private struct FakePages: PageReading {
        var page: PageText?
        func read(_ url: URL) async throws -> PageText {
            guard let page else { throw JobPostingImportError.unreachable }
            return page
        }
    }

    /// Answers with `answer`, after throwing `tooLong` for texts over `fits`
    /// characters; records the length of each text it's given.
    private final class FakeModel: PostingExtracting, @unchecked Sendable {
        var unavailableReason: JobPostingImportError?
        var characterBudget = 4_000
        var fits = Int.max
        var answer: Result<ModelPosting, PostingModelError> = .success(ModelPosting())
        private(set) var asked: [Int] = []

        func extract(from text: String, address: URL) async throws -> ModelPosting {
            asked.append(text.count)
            if text.count > fits { throw PostingModelError.tooLong }
            return try answer.get()
        }
        func prewarm() {}
    }

    private let url = URL(string: "https://jobs.lever.co/acme/123")!
    private var page: PageText {
        PageText(title: "Acme - iOS Engineer", text: "iOS Engineer\nAcme\nRemote\n$140,000 - $170,000",
                 finalURL: url)
    }

    @Test func readsThePageWithTheModel() async throws {
        let model = FakeModel()
        model.answer = .success(ModelPosting(roleTitle: "iOS Engineer", companyName: "Acme", workMode: .remote,
                                             source: .companySite, salaryMin: 140_000, salaryMax: 170_000,
                                             salaryCurrency: "USD", salaryPeriod: .year))
        let posting = try await JobPostingImporter(pages: FakePages(page: page), model: model).details(for: url)
        #expect(posting.siteName == "Lever")
        #expect(posting.details.roleTitle == "iOS Engineer")
        #expect(posting.details.source == .companySite)
        #expect(posting.details.salaryPeriod == .year)
    }

    @Test func withoutAppleIntelligenceNothingIsLoaded() async {
        let model = FakeModel()
        model.unavailableReason = .needsAppleIntelligence(.turnedOff)
        await #expect(throws: JobPostingImportError.needsAppleIntelligence(.turnedOff)) {
            try await JobPostingImporter(pages: FakePages(page: nil), model: model).details(for: url)
        }
        #expect(model.asked.isEmpty)
    }

    @Test func aPageTooLongIsRetriedWithLess() async throws {
        let model = FakeModel()
        model.characterBudget = 40
        model.fits = 25
        model.answer = .success(ModelPosting(companyName: "Acme"))
        let posting = try await JobPostingImporter(pages: FakePages(page: page), model: model).details(for: url)
        #expect(model.asked.count == 2)
        #expect(posting.details.companyName == "Acme")
    }

    @Test func noAnswerGivesEmptyDetails() async throws {
        let model = FakeModel()
        model.answer = .failure(.noAnswer)
        let posting = try await JobPostingImporter(pages: FakePages(page: page), model: model).details(for: url)
        #expect(posting.details.isEmpty)
        #expect(model.asked.count == 1)
    }

    @Test func anUnreachablePageThrows() async {
        await #expect(throws: JobPostingImportError.unreachable) {
            try await JobPostingImporter(pages: FakePages(page: nil), model: FakeModel()).details(for: url)
        }
    }

    @Test func onlyWebLinksAreRead() async {
        let model = FakeModel()
        await #expect(throws: JobPostingImportError.notAWebLink) {
            try await JobPostingImporter(pages: FakePages(page: page), model: model)
                .details(for: URL(string: "mailto:jobs@example.com")!)
        }
        #expect(model.asked.isEmpty)
    }

    @Test func namesTheSiteByItsLink() {
        #expect(PostingMapping.siteName(for: URL(string: "https://job-boards.greenhouse.io/acme/jobs/1")!) == "Greenhouse")
        #expect(PostingMapping.siteName(for: URL(string: "https://acme.wd5.myworkdayjobs.com/en-US/x")!) == "Workday")
        #expect(PostingMapping.siteName(for: URL(string: "https://www.acme.com/careers/1")!) == "acme.com")
    }
}
