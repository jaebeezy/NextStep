import Foundation
import FoundationModels

/// What the model read from a posting, before it's checked against the page.
/// A plain type, so tests make one without the model.
nonisolated struct ModelPosting: Equatable, Sendable {
    var isJobPosting = true
    var roleTitle: String?
    var level: String?
    var companyName: String?
    var location: String?
    var workMode: WorkMode?
    var source: JobSource?
    var salaryMin: Int?
    var salaryMax: Int?
    var salaryCurrency: String?
    var salaryPeriod: SalaryPeriod?
}

nonisolated enum PostingModelError: Error, Equatable {
    /// The text didn't fit the model's context window; try less.
    case tooLong
    /// The model declined to answer (its safety guardrails), or couldn't.
    case noAnswer
}

/// Reads a posting's details from its text. Swapped out in tests.
nonisolated protocol PostingExtracting: Sendable {
    /// Nil when the model can be used; otherwise the error to show.
    var unavailableReason: JobPostingImportError? { get }
    /// About how much page text fits in one request.
    var characterBudget: Int { get }
    /// `address` is the page's link, which tells the model what site it's on.
    func extract(from text: String, address: URL) async throws -> ModelPosting
    /// Loads the model ahead of use, so the first answer comes sooner.
    func prewarm()
}

/// Apple's on-device language model (Foundation Models, Apple Intelligence).
/// It runs on the phone: free, offline, and the page never leaves the device.
nonisolated struct PostingModelReader: PostingExtracting {
    private var model: SystemLanguageModel { .default }

    var unavailableReason: JobPostingImportError? {
        switch model.availability {
        case .available: nil
        case .unavailable(let reason): .needsAppleIntelligence(Self.reason(reason))
        }
    }

    private static func reason(_ reason: SystemLanguageModel.Availability.UnavailableReason)
        -> JobPostingImportError.ModelUnavailable {
        switch reason {
        case .deviceNotEligible: .deviceNotEligible
        case .appleIntelligenceNotEnabled: .turnedOff
        case .modelNotReady: .notReady
        @unknown default: .notReady
        }
    }

    /// The context window, less room for the instructions, the answer's
    /// schema and the answer, at a cautious three characters a token.
    /// A page over budget is caught by `tokenCount` before the request.
    var characterBudget: Int {
        max(model.contextSize - Self.reservedTokens, 500) * 3
    }

    private static let reservedTokens = 1_300

    private static let instructions = """
        You read the text of a web page and pull out the details of the job posting on it.
        Copy the job title, company name and location exactly as the page writes them.
        Fill a field only when the page states it. Leave it empty otherwise: never guess.
        Write pay as whole amounts in full units, like 150000 for $150K, with the period the page gives.
        Name the site the posting is on from the page's address.
        """

    func extract(from text: String, address: URL) async throws -> ModelPosting {
        let prompt = "Page address: \(address.absoluteString)\n\nWeb page text:\n\(text)"
        if let tokens = try? await model.tokenCount(for: Prompt(prompt)),
           tokens + Self.reservedTokens > model.contextSize {
            throw PostingModelError.tooLong
        }
        // A new session each time: answers don't depend on earlier pages.
        let session = LanguageModelSession(model: model, instructions: Self.instructions)
        do {
            let response = try await session.respond(
                to: prompt, generating: ExtractedPosting.self,
                // Greedy: the same page always gets the same answer.
                options: GenerationOptions(sampling: .greedy))
            return response.content.modelPosting
        } catch let error as LanguageModelSession.GenerationError {
            if case .exceededContextWindowSize = error { throw PostingModelError.tooLong }
            throw PostingModelError.noAnswer
        } catch {
            // The model runs in another process, and some failures reach the
            // app only as a bare NSError; any of them means no answer.
            throw PostingModelError.noAnswer
        }
    }

    func prewarm() {
        guard unavailableReason == nil else { return }
        LanguageModelSession(model: model, instructions: Self.instructions).prewarm()
    }
}

// MARK: The answer's shape

/// The fields the model fills. `@Generable` makes the framework constrain the
/// model's output to exactly this shape, so there's no JSON to parse.
/// Properties are generated in order, so the page check comes first.
@Generable
nonisolated struct ExtractedPosting {
    @Guide(description: "True if the page describes one specific job opening. False for sign-in pages, search results, lists of jobs, and error pages.")
    var isJobPosting: Bool

    @Guide(description: "The job title, exactly as written on the page")
    var roleTitle: String?

    @Guide(description: "The seniority the title or page states, in a word or two, like Intern, New grad, Junior, Senior, Staff, Principal or Level II. Empty if none is stated.")
    var level: String?

    @Guide(description: "The name of the company that is hiring")
    var companyName: String?

    @Guide(description: "Where the job is based, such as a city and state, exactly as written")
    var location: String?

    @Guide(description: "Only if the page says whether the job is remote, hybrid or on-site")
    var workMode: ExtractedWorkMode?

    @Guide(description: "The kind of site the posting is on, judged by the page's address: LinkedIn, Indeed, another job board (Glassdoor, Wellfound, ZipRecruiter…), or the company's own careers site, including hiring systems such as Greenhouse, Lever, Ashby and Workday")
    var foundOn: ExtractedSource

    @Guide(description: "The lowest pay in the stated range, a whole number in full units: 150000, not 150")
    var salaryMin: Int?

    @Guide(description: "The highest pay in the stated range, a whole number in full units")
    var salaryMax: Int?

    @Guide(description: "The pay's three-letter ISO currency code, like USD")
    var salaryCurrency: String?

    @Guide(description: "What the pay is per. If the page doesn't say, judge by the amount: up to a few hundred is hourly, tens of thousands or more is yearly.")
    var salaryPeriod: ExtractedPayPeriod?

    var modelPosting: ModelPosting {
        ModelPosting(isJobPosting: isJobPosting, roleTitle: roleTitle, level: level, companyName: companyName,
                     location: location, workMode: workMode?.workMode, source: foundOn.source,
                     salaryMin: salaryMin, salaryMax: salaryMax, salaryCurrency: salaryCurrency,
                     salaryPeriod: salaryPeriod?.salaryPeriod)
    }
}

@Generable
nonisolated enum ExtractedWorkMode {
    case onsite, hybrid, remote

    var workMode: WorkMode {
        switch self {
        case .onsite: .onsite
        case .hybrid: .hybrid
        case .remote: .remote
        }
    }
}

@Generable
nonisolated enum ExtractedSource {
    case linkedin, indeed, otherJobBoard, companySite

    var source: JobSource {
        switch self {
        case .linkedin: .linkedin
        case .indeed: .indeed
        case .otherJobBoard: .jobBoard
        case .companySite: .companySite
        }
    }
}

@Generable
nonisolated enum ExtractedPayPeriod {
    case year, month, hour

    var salaryPeriod: SalaryPeriod {
        switch self {
        case .year: .year
        case .month: .month
        case .hour: .hour
        }
    }
}

// MARK: Checking the answer

/// Turns the model's answer into form details, keeping only what the page
/// backs up. A small model can slip, so a title, company or location must
/// appear in the page's text, and a salary's numbers must too. The level,
/// work mode, site and pay period are the model's call.
/// Pure, so it's unit-tested.
nonisolated enum PostingExtraction {
    static func details(from answer: ModelPosting, searchText: String) -> PostingDetails {
        guard answer.isJobPosting else { return PostingDetails() }
        func onPage(_ value: String?) -> String? {
            guard let value = PostingMapping.cleaned(value),
                  searchText.contains(PostingText.searchable(value)) else { return nil }
            return value
        }

        var details = PostingDetails()
        details.roleTitle = onPage(answer.roleTitle)
        details.level = PostingMapping.cleaned(answer.level)
        details.companyName = onPage(answer.companyName)
        details.location = onPage(answer.location)
        details.workMode = answer.workMode
        details.source = answer.source

        let amounts = amounts(in: searchText)
        let low = answer.salaryMin.flatMap { amount($0, foundIn: amounts) }
        let high = answer.salaryMax.flatMap { amount($0, foundIn: amounts) }
        if low != nil || high != nil {
            // A range written backwards is put the right way round.
            details.salaryMin = [low, high].compactMap(\.self).min()
            details.salaryMax = low != nil && high != nil ? max(low!, high!) : nil
            if details.salaryMin == details.salaryMax { details.salaryMax = nil }
            details.salaryCurrency = answer.salaryCurrency.flatMap(currencyCode)
            details.salaryPeriod = answer.salaryPeriod
        }
        return details
    }

    /// The amount if the page has it: as written, or in thousands when the
    /// model copied "150" from "$150K".
    private static func amount(_ value: Int, foundIn amounts: Set<Int>) -> Int? {
        guard value > 0 else { return nil }
        if amounts.contains(value) { return value }
        // Hourly pay with cents ("$45.50") rounds either way.
        if value < 1_000, amounts.contains(value + 1) || amounts.contains(value - 1) { return value }
        if value < 1_000, amounts.contains(value * 1_000) { return value * 1_000 }
        return nil
    }

    /// Every amount the text mentions: "150,000", "150000", "$150K",
    /// "1.2M" and "45.50", rounded to whole units.
    static func amounts(in text: String) -> Set<Int> {
        let pattern = /(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d+))?\s*([km])?\b/
        var found = Set<Int>()
        for match in text.lowercased().matches(of: pattern) {
            let whole = match.1.filter(\.isNumber)
            let fraction = match.2.map { "." + $0 } ?? ""
            guard var value = Double(whole + fraction) else { continue }
            switch match.3 {
            case "k": value *= 1_000
            case "m": value *= 1_000_000
            default: break
            }
            guard value > 0, value < Double(Int32.max) else { continue }
            found.insert(Int(value.rounded()))
        }
        return found
    }

    /// A three-letter code like "USD"; nil for anything else.
    private static func currencyCode(_ text: String) -> String? {
        let code = text.trimmingCharacters(in: .whitespaces).uppercased()
        return code.count == 3 && code.allSatisfy(\.isLetter) ? code : nil
    }
}
