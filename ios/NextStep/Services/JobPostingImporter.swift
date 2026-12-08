import Foundation

/// Reads what a job posting link says about the job.
protocol JobPostingImporting: Sendable {
    func details(for url: URL) async throws -> ImportedPosting
}

/// The details found, and where they came from ("Greenhouse"), for the
/// form's summary line.
nonisolated struct ImportedPosting: Equatable, Sendable {
    var details: PostingDetails
    var siteName: String?
}

nonisolated enum JobPostingImportError: LocalizedError, Equatable {
    case notAWebLink
    case unreachable

    var errorDescription: String? {
        switch self {
        case .notAWebLink: "That doesn't look like a web link."
        case .unreachable: "Couldn't load that page. Check the link and your connection."
        }
    }
}

/// Reads a posting on the device, from structured data only, so a field is
/// either filled correctly or left for the user:
///
/// - Greenhouse, Lever and Ashby links also ask that hiring system's public
///   job-board API, which has the salary and work mode.
/// - Every page is checked for the schema.org `JobPosting` data that career
///   sites publish for search engines.
///
/// Pages with neither (LinkedIn and Indeed hide theirs from logged-out
/// visitors) give back empty details, and the form says so.
nonisolated struct JobPostingImporter: JobPostingImporting {
    /// Fetches a URL. Swapped out in tests.
    var load: @Sendable (URLRequest) async throws -> Data = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw JobPostingImportError.unreachable
        }
        return data
    }

    @concurrent
    func details(for url: URL) async throws -> ImportedPosting {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else {
            throw JobPostingImportError.notAWebLink
        }
        // The page first: a careers page's HTML can name the Greenhouse board
        // that the API call needs.
        let html = try? await text(at: url)
        let fromPage = html.map(Self.jobPosting(inHTML:)) ?? PostingDetails()
        let fromAPI = try? await apiDetails(for: url, page: html)

        guard html != nil || fromAPI != nil else { throw JobPostingImportError.unreachable }
        let details = (fromAPI?.details ?? PostingDetails()).merging(fromPage)
        return ImportedPosting(details: details, siteName: fromAPI?.siteName)
    }

    // MARK: Fetching

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) NextStep", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func text(at url: URL) async throws -> String {
        String(decoding: try await load(request(url)), as: UTF8.self)
    }

    private func json(at url: URL) async throws -> Any {
        try JSONSerialization.jsonObject(with: try await load(request(url)))
    }

    // MARK: Hiring system APIs

    private func apiDetails(for url: URL, page: String?) async throws -> ImportedPosting? {
        let host = url.host()?.lowercased() ?? ""
        let path = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func queryValue(_ name: String) -> String? { query.first { $0.name == name }?.value }

        // Greenhouse: job-boards.greenhouse.io/{board}/jobs/{id}, an embed link
        // with ?for={board}&token={id}, or a careers page with ?gh_jid={id}
        // whose HTML names the board.
        if host.hasSuffix("greenhouse.io") {
            if path.count >= 3, path[1] == "jobs" {
                return try await greenhouse(board: path[0], job: path[2])
            }
            if let board = queryValue("for"), let job = queryValue("token") {
                return try await greenhouse(board: board, job: job)
            }
        }
        if let job = queryValue("gh_jid"), let page, let board = Self.greenhouseBoard(inHTML: page) {
            return try await greenhouse(board: board, job: job)
        }
        // Lever: jobs.lever.co/{company}/{id}
        if host == "jobs.lever.co", path.count >= 2 {
            return try await lever(company: path[0], posting: path[1])
        }
        // Ashby: jobs.ashbyhq.com/{org}/{id}
        if host == "jobs.ashbyhq.com", path.count >= 2 {
            return try await ashby(org: path[0], job: path[1])
        }
        return nil
    }

    private func greenhouse(board: String, job: String) async throws -> ImportedPosting {
        let api = URL(string: "https://boards-api.greenhouse.io/v1/boards/\(board)/jobs/\(job)?pay_transparency=true")!
        return ImportedPosting(details: Self.greenhouseJob(try await json(at: api)), siteName: "Greenhouse")
    }

    private func lever(company: String, posting: String) async throws -> ImportedPosting {
        let api = URL(string: "https://api.lever.co/v0/postings/\(company)/\(posting)")!
        return ImportedPosting(details: Self.leverPosting(try await json(at: api)), siteName: "Lever")
    }

    private func ashby(org: String, job: String) async throws -> ImportedPosting {
        let api = URL(string: "https://api.ashbyhq.com/posting-api/job-board/\(org)?includeCompensation=true")!
        return ImportedPosting(details: Self.ashbyJob(job, inBoard: try await json(at: api)), siteName: "Ashby")
    }

    // MARK: Parsing (static, so tests feed it saved responses)

    /// `GET boards-api.greenhouse.io/v1/boards/{board}/jobs/{id}?pay_transparency=true`
    static func greenhouseJob(_ json: Any) -> PostingDetails {
        guard let job = json as? [String: Any] else { return PostingDetails() }
        var details = PostingDetails()
        details.roleTitle = PostingMapping.cleaned(job["title"] as? String)
        details.companyName = PostingMapping.cleaned(job["company_name"] as? String)
        details.location = PostingMapping.cleaned((job["location"] as? [String: Any])?["name"] as? String)
        // Pay is in cents, and Greenhouse doesn't say per what.
        if let pay = (job["pay_input_ranges"] as? [[String: Any]])?.first {
            details.salaryMin = PostingMapping.amount(pay["min_cents"]).map { $0 / 100 }
            details.salaryMax = PostingMapping.amount(pay["max_cents"]).map { $0 / 100 }
            details.salaryCurrency = pay["currency_type"] as? String
            if let amount = details.salaryMax ?? details.salaryMin {
                details.salaryPeriod = PostingMapping.impliedPeriod(forAmount: amount)
            }
        }
        return details
    }

    /// `GET api.lever.co/v0/postings/{company}/{id}`. The company's name isn't
    /// in it; the page's JSON-LD supplies that.
    static func leverPosting(_ json: Any) -> PostingDetails {
        guard let posting = json as? [String: Any] else { return PostingDetails() }
        var details = PostingDetails()
        details.roleTitle = PostingMapping.cleaned(posting["text"] as? String)
        details.location = PostingMapping.cleaned((posting["categories"] as? [String: Any])?["location"] as? String)
        details.workMode = (posting["workplaceType"] as? String).flatMap(PostingMapping.workMode(from:))
        if let salary = posting["salaryRange"] as? [String: Any] {
            details.salaryMin = PostingMapping.amount(salary["min"])
            details.salaryMax = PostingMapping.amount(salary["max"])
            details.salaryCurrency = salary["currency"] as? String
            details.salaryPeriod = (salary["interval"] as? String).flatMap(PostingMapping.salaryPeriod(from:))
        }
        return details
    }

    /// `GET api.ashbyhq.com/posting-api/job-board/{org}?includeCompensation=true`
    /// lists every job on the board; this picks out the one in the link.
    static func ashbyJob(_ id: String, inBoard json: Any) -> PostingDetails {
        let jobs = (json as? [String: Any])?["jobs"] as? [[String: Any]] ?? []
        guard let job = jobs.first(where: { ($0["id"] as? String)?.lowercased() == id.lowercased() }) else {
            return PostingDetails()
        }
        var details = PostingDetails()
        details.roleTitle = PostingMapping.cleaned(job["title"] as? String)
        details.location = PostingMapping.cleaned(job["location"] as? String)
        details.workMode = (job["workplaceType"] as? String).flatMap(PostingMapping.workMode(from:))
            ?? ((job["isRemote"] as? Bool) == true ? .remote : nil)
        let components = (job["compensation"] as? [String: Any])?["summaryComponents"] as? [[String: Any]] ?? []
        if let salary = components.first(where: { ($0["compensationType"] as? String) == "Salary" }) {
            details.salaryMin = PostingMapping.amount(salary["minValue"])
            details.salaryMax = PostingMapping.amount(salary["maxValue"])
            details.salaryCurrency = salary["currencyCode"] as? String
            details.salaryPeriod = (salary["interval"] as? String).flatMap(PostingMapping.salaryPeriod(from:))
        }
        return details
    }

    /// The Greenhouse board a careers page embeds, from its
    /// `greenhouse.io/embed/job_board?for={board}` script or frame.
    static func greenhouseBoard(inHTML html: String) -> String? {
        let pattern = #"greenhouse\.io/embed/job_(?:board|app)(?:/js)?\?(?:[^"'\s]*&)?for=([A-Za-z0-9_-]+)"#
        guard let match = html.firstMatch(of: try! Regex(pattern)),
              let board = match.output[1].substring else { return nil }
        return String(board)
    }

    /// The schema.org `JobPosting` in a page's `application/ld+json` scripts.
    static func jobPosting(inHTML html: String) -> PostingDetails {
        let pattern = #"<script[^>]*type=["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        for match in html.matches(of: try! Regex(pattern)) {
            guard let body = match.output[1].substring,
                  let data = String(body).data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let posting = findJobPosting(in: json) else { continue }
            return details(fromJobPosting: posting)
        }
        return PostingDetails()
    }

    /// The JobPosting object, whether the script holds it alone, in a list, or in an `@graph`.
    private static func findJobPosting(in json: Any) -> [String: Any]? {
        if let list = json as? [Any] {
            return list.lazy.compactMap(findJobPosting(in:)).first
        }
        guard let object = json as? [String: Any] else { return nil }
        let type = object["@type"]
        if (type as? String) == "JobPosting" || (type as? [String])?.contains("JobPosting") == true {
            return object
        }
        return (object["@graph"]).flatMap(findJobPosting(in:))
    }

    private static func details(fromJobPosting posting: [String: Any]) -> PostingDetails {
        var details = PostingDetails()
        details.roleTitle = PostingMapping.cleaned(posting["title"] as? String)
        let organization = posting["hiringOrganization"]
        details.companyName = PostingMapping.cleaned(
            (organization as? [String: Any])?["name"] as? String ?? organization as? String)
        details.location = location(from: posting["jobLocation"])
        if let type = posting["jobLocationType"] as? String {
            details.workMode = PostingMapping.workMode(from: type)
        }
        if let salary = posting["baseSalary"] as? [String: Any] {
            let value = salary["value"] as? [String: Any]
            details.salaryMin = PostingMapping.amount(value?["minValue"] ?? value?["value"])
            details.salaryMax = PostingMapping.amount(value?["maxValue"])
            details.salaryCurrency = salary["currency"] as? String
            details.salaryPeriod = (value?["unitText"] as? String).flatMap(PostingMapping.salaryPeriod(from:))
        }
        return details
    }

    /// "City, Region" from the first `jobLocation`'s address.
    private static func location(from json: Any?) -> String? {
        let place = (json as? [Any])?.first ?? json
        let address = (place as? [String: Any])?["address"]
        if let text = address as? String { return PostingMapping.cleaned(text) }
        guard let address = address as? [String: Any] else { return nil }
        let locality = PostingMapping.cleaned(address["addressLocality"] as? String)
        let region = PostingMapping.cleaned(address["addressRegion"] as? String)
        let country = PostingMapping.cleaned(address["addressCountry"] as? String
                                             ?? (address["addressCountry"] as? [String: Any])?["name"] as? String)
        switch (locality, region) {
        case let (locality?, region?) where !locality.contains(region): return "\(locality), \(region)"
        case let (locality?, _): return locality
        case let (nil, region?): return region
        case (nil, nil): return country
        }
    }
}
