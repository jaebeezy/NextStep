import Foundation
import Testing
@testable import NextStep

/// Cut-down copies of real responses (December 2026), keeping the fields the
/// importer reads.
private enum Sample {
    static let greenhouseJob = """
    {"id": 8945798002, "title": "Account Executive, Media &amp; Entertainment",
     "company_name": "Discord",
     "location": {"name": "Los Angeles Metropolitan Area or New York City Metropolitan Area"},
     "pay_input_ranges": [{"min_cents": 27200000, "max_cents": 30600000, "currency_type": "USD",
                           "title": "On Target Earnings"}]}
    """

    static let leverPosting = """
    {"id": "b24fe5e5-dcb2-4238-a883-5fdb6bd404db", "text": "Accounting Analyst, Content Accounting",
     "categories": {"department": "Finance", "location": "New York, NY", "team": "Accounting"},
     "workplaceType": "hybrid",
     "salaryRange": {"min": 75645, "currency": "USD", "interval": "per-year-salary", "max": 94556}}
    """

    static let leverPage = """
    <html><head><meta property="og:title" content="Spotify - Accounting Analyst, Content Accounting">
    <script type="application/ld+json">{"@context" : "http://schema.org","@type" : "JobPosting",
    "title" : "Accounting Analyst, Content Accounting",
    "hiringOrganization" : {"@type" : "Organization","name": "Spotify"},
    "jobLocation":{"@type" : "Place","address" : {"@type" : "PostalAddress",
    "addressLocality" : "New York, NY","addressRegion" : null,"addressCountry" : null}},
    "employmentType" : null,"datePosted" : "2026-11-13"}</script></head><body></body></html>
    """

    static let ashbyBoard = """
    {"apiVersion": "1", "jobs": [
      {"id": "11111111-0000-0000-0000-000000000000", "title": "Some Other Job", "location": "Remote"},
      {"id": "8fb1615c-34bf-47c4-a1d1-b7b2f836bbd3",
       "title": "Technical Program Manager, Compute Infrastructure",
       "location": "San Francisco", "isRemote": true, "workplaceType": "Hybrid",
       "compensation": {"summaryComponents": [
         {"compensationType": "Salary", "interval": "1 YEAR", "currencyCode": "USD",
          "minValue": 207000, "maxValue": 285000},
         {"compensationType": "EquityCashValue", "interval": "1 YEAR", "currencyCode": "USD",
          "minValue": null, "maxValue": null}]}}]}
    """

    static let ashbyPage = """
    <script type="application/ld+json">{"@context":"https://schema.org/","@type":"JobPosting",
    "title":"Technical Program Manager, Compute Infrastructure",
    "hiringOrganization":{"@type":"Organization","name":"OpenAI","sameAs":"https://openai.com/"},
    "jobLocation":{"@type":"Place","address":{"@type":"PostalAddress","addressLocality":"San Francisco",
    "addressRegion":"California","addressCountry":"United States"}}}</script>
    """

    /// A careers page that isn't on any hiring system we know, in an `@graph`,
    /// with an hourly wage as strings.
    static let careersPage = """
    <script type='application/ld+json'>{"@context":"https://schema.org","@graph":[
      {"@type":"WebSite","name":"Acme Careers"},
      {"@type":"JobPosting","title":"Junior Barista &#8211; Downtown",
       "hiringOrganization":"Acme Coffee",
       "jobLocationType":"TELECOMMUTE",
       "jobLocation":[{"@type":"Place","address":{"addressLocality":"Portland","addressRegion":"OR"}}],
       "baseSalary":{"@type":"MonetaryAmount","currency":"usd",
         "value":{"@type":"QuantitativeValue","minValue":"18.50","maxValue":"22","unitText":"HOUR"}}}]}
    </script>
    """

    static let greenhouseEmbedPage = """
    <div id="grnhse_app"></div>
    <script src="https://boards.greenhouse.io/embed/job_board/js?for=discord"></script>
    """
}

struct JobPostingImporterTests {
    private func json(_ text: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text.utf8))
    }

    // MARK: Hiring system APIs

    @Test func readsAGreenhouseJob() throws {
        let details = JobPostingImporter.greenhouseJob(try json(Sample.greenhouseJob))
        #expect(details.roleTitle == "Account Executive, Media & Entertainment")
        #expect(details.companyName == "Discord")
        #expect(details.location == "Los Angeles Metropolitan Area or New York City Metropolitan Area")
        #expect(details.salaryMin == 272_000)
        #expect(details.salaryMax == 306_000)
        #expect(details.salaryCurrency == "USD")
        #expect(details.salaryPeriod == .year)
    }

    @Test func readsALeverPosting() throws {
        let details = JobPostingImporter.leverPosting(try json(Sample.leverPosting))
        #expect(details.roleTitle == "Accounting Analyst, Content Accounting")
        #expect(details.companyName == nil)  // supplied by the page
        #expect(details.location == "New York, NY")
        #expect(details.workMode == .hybrid)
        #expect(details.salaryMin == 75_645)
        #expect(details.salaryMax == 94_556)
        #expect(details.salaryPeriod == .year)
    }

    @Test func picksTheLinkedJobFromAnAshbyBoard() throws {
        let board = try json(Sample.ashbyBoard)
        let details = JobPostingImporter.ashbyJob("8FB1615C-34BF-47C4-A1D1-B7B2F836BBD3", inBoard: board)
        #expect(details.roleTitle == "Technical Program Manager, Compute Infrastructure")
        #expect(details.workMode == .hybrid)  // workplaceType wins over isRemote
        #expect(details.salaryMin == 207_000)
        #expect(details.salaryMax == 285_000)
        #expect(details.salaryPeriod == .year)
        #expect(JobPostingImporter.ashbyJob("not-on-the-board", inBoard: board).isEmpty)
    }

    // MARK: Page data

    @Test func readsJobPostingDataFromAPage() {
        let details = JobPostingImporter.jobPosting(inHTML: Sample.leverPage)
        #expect(details.roleTitle == "Accounting Analyst, Content Accounting")
        #expect(details.companyName == "Spotify")
        #expect(details.location == "New York, NY")
    }

    @Test func readsAJobPostingInsideAGraphWithAnHourlyWage() {
        let details = JobPostingImporter.jobPosting(inHTML: Sample.careersPage)
        #expect(details.roleTitle == "Junior Barista – Downtown")
        #expect(details.companyName == "Acme Coffee")
        #expect(details.location == "Portland, OR")
        #expect(details.workMode == .remote)
        #expect(details.salaryMin == 19)  // 18.50 rounds to a whole number
        #expect(details.salaryMax == 22)
        #expect(details.salaryCurrency == "usd")
        #expect(details.salaryPeriod == .hour)
    }

    @Test func aPageWithoutJobDataGivesNothing() {
        #expect(JobPostingImporter.jobPosting(inHTML: "<html><title>Sign in</title></html>").isEmpty)
    }

    @Test func findsTheGreenhouseBoardACareersPageEmbeds() {
        #expect(JobPostingImporter.greenhouseBoard(inHTML: Sample.greenhouseEmbedPage) == "discord")
        #expect(JobPostingImporter.greenhouseBoard(inHTML: Sample.careersPage) == nil)
    }

    // MARK: End to end, with a fake network

    /// Serves canned responses by URL prefix and records what was asked for.
    private final class FakeWeb: @unchecked Sendable {
        var pages: [String: String] = [:]
        private(set) var requested: [String] = []

        func load(_ request: URLRequest) throws -> Data {
            let url = request.url!.absoluteString
            requested.append(url)
            guard let page = pages.first(where: { url.hasPrefix($0.key) })?.value else {
                throw JobPostingImportError.unreachable
            }
            return Data(page.utf8)
        }
    }

    private func importer(_ web: FakeWeb) -> JobPostingImporter {
        JobPostingImporter(load: { try web.load($0) })
    }

    @Test func aLeverLinkCombinesTheAPIAndThePage() async throws {
        let web = FakeWeb()
        web.pages = [
            "https://jobs.lever.co/spotify/": Sample.leverPage,
            "https://api.lever.co/v0/postings/spotify/b24fe5e5": Sample.leverPosting,
        ]
        let url = URL(string: "https://jobs.lever.co/spotify/b24fe5e5-dcb2-4238-a883-5fdb6bd404db")!
        let posting = try await importer(web).details(for: url)
        #expect(posting.siteName == "Lever")
        #expect(posting.details.companyName == "Spotify")  // from the page
        #expect(posting.details.workMode == .hybrid)       // from the API
        #expect(posting.details.salaryMax == 94_556)
    }

    @Test func aCareersPageWithGhJidAsksGreenhouse() async throws {
        let web = FakeWeb()
        web.pages = [
            "https://discord.com/careers": Sample.greenhouseEmbedPage,
            "https://boards-api.greenhouse.io/v1/boards/discord/jobs/8945798002": Sample.greenhouseJob,
        ]
        let url = URL(string: "https://discord.com/careers?gh_jid=8945798002")!
        let posting = try await importer(web).details(for: url)
        #expect(posting.siteName == "Greenhouse")
        #expect(posting.details.companyName == "Discord")
    }

    @Test func anUnreadablePageGivesEmptyDetails() async throws {
        let web = FakeWeb()
        web.pages = ["https://www.linkedin.com/jobs/view/123": "<html>Sign in to view</html>"]
        let posting = try await importer(web).details(for: URL(string: "https://www.linkedin.com/jobs/view/123")!)
        #expect(posting.details.isEmpty)
        #expect(posting.siteName == nil)
    }

    @Test func anUnreachablePageThrows() async {
        await #expect(throws: JobPostingImportError.unreachable) {
            try await importer(FakeWeb()).details(for: URL(string: "https://example.com/job/1")!)
        }
    }

    @Test func onlyWebLinksAreFetched() async {
        let web = FakeWeb()
        await #expect(throws: JobPostingImportError.notAWebLink) {
            try await importer(web).details(for: URL(string: "mailto:jobs@example.com")!)
        }
        #expect(web.requested.isEmpty)
    }
}
