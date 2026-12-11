import Foundation

/// Reads what a job posting link says about the job.
protocol JobPostingImporting: Sendable {
    func details(for url: URL) async throws -> ImportedPosting
    /// Gets ready to read, ahead of a link being entered.
    func prewarm()
}

extension JobPostingImporting {
    func prewarm() {}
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
    /// Reading postings uses Apple Intelligence, and it can't be used now.
    case needsAppleIntelligence(ModelUnavailable)

    enum ModelUnavailable: Equatable, Sendable {
        case deviceNotEligible, turnedOff, notReady
    }

    var errorDescription: String? {
        switch self {
        case .notAWebLink: "That doesn't look like a web link."
        case .unreachable: "Couldn't load that page. Check the link and your connection."
        case .needsAppleIntelligence(.deviceNotEligible):
            "Filling in from a link needs Apple Intelligence, which this device doesn't have."
        case .needsAppleIntelligence(.turnedOff):
            "Turn on Apple Intelligence in Settings to fill in from a link."
        case .needsAppleIntelligence(.notReady):
            "Apple Intelligence is still getting ready. Try again in a few minutes."
        }
    }
}

/// Reads a posting the way a person would: loads the page, takes its text,
/// and has Apple's on-device model pick out the details. Answers are checked
/// against the page, so a field is either filled from what it says or left
/// for the user.
nonisolated struct JobPostingImporter: JobPostingImporting {
    var pages: any PageReading = WebPageReader()
    var model: any PostingExtracting = PostingModelReader()

    /// How many times to try with less text when a page doesn't fit the model.
    private static let attempts = 3

    @concurrent
    func details(for url: URL) async throws -> ImportedPosting {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else {
            throw JobPostingImportError.notAWebLink
        }
        // Before loading anything: without the model there's nothing to read with.
        if let reason = model.unavailableReason { throw reason }

        let page = try await pages.read(url)
        let source = PostingText.source(of: page)
        let siteName = PostingMapping.siteName(for: page.finalURL) ?? PostingMapping.siteName(for: url)

        var budget = model.characterBudget
        for _ in 0..<Self.attempts {
            do {
                let answer = try await model.extract(from: PostingText.trimmed(source.lines, toCharacters: budget),
                                                     address: page.finalURL)
                return ImportedPosting(details: PostingExtraction.details(from: answer, searchText: source.searchText),
                                       siteName: siteName)
            } catch PostingModelError.tooLong {
                budget /= 2
            } catch PostingModelError.noAnswer {
                break
            }
        }
        // No answer: the form says it couldn't read the page.
        return ImportedPosting(details: PostingDetails(), siteName: siteName)
    }

    func prewarm() {
        model.prewarm()
    }
}
