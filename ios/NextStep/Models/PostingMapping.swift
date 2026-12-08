import Foundation

/// What a job posting says about the job, as far as a page or a hiring
/// system's API tells us. Every field is optional: only what was found is set.
nonisolated struct PostingDetails: Equatable, Sendable {
    var roleTitle: String?
    var companyName: String?
    var location: String?
    var workMode: WorkMode?
    var salaryMin: Int?
    var salaryMax: Int?
    var salaryCurrency: String?
    var salaryPeriod: SalaryPeriod?

    var isEmpty: Bool { self == PostingDetails() }

    /// These details, with blanks filled in from `other`.
    func merging(_ other: PostingDetails) -> PostingDetails {
        var merged = self
        merged.roleTitle = roleTitle ?? other.roleTitle
        merged.companyName = companyName ?? other.companyName
        merged.location = location ?? other.location
        merged.workMode = workMode ?? other.workMode
        if salaryMin == nil && salaryMax == nil {
            merged.salaryMin = other.salaryMin
            merged.salaryMax = other.salaryMax
            merged.salaryCurrency = other.salaryCurrency
            merged.salaryPeriod = other.salaryPeriod
        }
        return merged
    }
}

/// Turns the words and numbers job postings use into the app's own values.
/// Pure functions, so the rules are unit-tested.
nonisolated enum PostingMapping {
    /// The level a job title implies, like "Senior" for "Senior iOS Engineer".
    static func level(fromTitle title: String) -> String? {
        let words = title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let text = " " + words.joined(separator: " ") + " "
        func has(_ phrase: String) -> Bool { text.contains(" \(phrase) ") }

        if has("intern") || has("internship") { return "Intern" }
        if has("new grad") || has("new graduate") || has("university grad") || has("early career") {
            return "New grad"
        }
        if has("senior staff") { return "Senior Staff" }
        if has("principal") { return "Principal" }
        if has("staff") { return "Staff" }
        if has("senior") || has("sr") { return "Senior" }
        if has("lead") { return "Lead" }
        if has("junior") || has("jr") { return "Junior" }
        if has("associate") { return "Associate" }
        if has("entry level") { return "Entry level" }
        // Numbered levels, as in "Software Engineer II". The original title's
        // case matters here: a lone "I" only counts when written as a capital.
        let original = title.components(separatedBy: CharacterSet.alphanumerics.inverted)
        for numeral in ["IV", "III", "II"] where original.contains(numeral) {
            return "Level \(numeral)"
        }
        return nil
    }

    /// Where the posting was found, judged by the link's host.
    static func source(for url: URL) -> JobSource? {
        guard let host = url.host()?.lowercased() else { return nil }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

        if on("linkedin.com") { return .linkedin }
        if on("indeed.com") { return .indeed }
        let jobBoards = ["glassdoor.com", "ziprecruiter.com", "wellfound.com", "angel.co", "builtin.com",
                         "dice.com", "monster.com", "simplyhired.com", "joinhandshake.com",
                         "workatastartup.com", "otta.com", "welcometothejungle.com", "hired.com"]
        if jobBoards.contains(where: on) { return .jobBoard }
        // Hiring systems (Greenhouse, Lever, Ashby…) host the company's own
        // postings, so they count as the company's site, as do careers pages.
        return .companySite
    }

    /// "Remote", "Hybrid", "OnSite", "TELECOMMUTE" and the like.
    static func workMode(from text: String) -> WorkMode? {
        let key = text.lowercased().filter(\.isLetter)
        if key.contains("hybrid") { return .hybrid }
        if key.contains("remote") || key.contains("telecommute") { return .remote }
        if key.contains("onsite") || key.contains("inoffice") || key.contains("inperson") { return .onsite }
        return nil
    }

    /// "YEAR", "1 YEAR", "per-year-salary", "HOUR", "per-hour-wage", "MONTH"…
    static func salaryPeriod(from text: String) -> SalaryPeriod? {
        let key = text.lowercased()
        if key.contains("hour") { return .hour }
        if key.contains("month") { return .month }
        if key.contains("year") || key.contains("annual") || key.contains("annum") { return .year }
        return nil
    }

    /// For sites that list a range without saying per what: amounts under
    /// 1,000 are hourly, anything else is yearly.
    static func impliedPeriod(forAmount amount: Int) -> SalaryPeriod {
        amount < 1_000 ? .hour : .year
    }

    /// A whole-number amount from a JSON number or a string like "150000.00".
    static func amount(_ value: Any?) -> Int? {
        let number: Double? = switch value {
        case let number as NSNumber: number.doubleValue
        case let text as String: Double(text.filter { $0.isNumber || $0 == "." })
        default: nil
        }
        guard let number, number > 0, number < Double(Int32.max) else { return nil }
        return Int(number.rounded())
    }

    /// Text from a page, with HTML entities decoded and spaces tidied.
    /// Nil if nothing is left.
    static func cleaned(_ text: String?) -> String? {
        guard var text else { return nil }
        let named = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " "]
        for (entity, character) in named {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        // Numeric entities: &#39; and &#x27;.
        while let range = text.range(of: "&#[xX]?[0-9a-fA-F]+;", options: .regularExpression) {
            let code = text[range].dropFirst(2).dropLast()
            let value = code.first.map { $0 == "x" || $0 == "X" } == true
                ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            text.replaceSubrange(range, with: value.flatMap(Unicode.Scalar.init).map { String($0) } ?? "")
        }
        let tidy = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return tidy.isEmpty ? nil : tidy
    }
}

extension ApplicationDraft {
    /// The currencies the form offers.
    static let currencies = ["USD", "CAD", "EUR", "GBP", "AUD", "JPY", "KRW", "INR", "SGD"]

    /// This draft with its empty fields filled in from a posting, and how many
    /// fields were filled. Anything already typed is kept.
    func filling(with details: PostingDetails, from url: URL?) -> (draft: ApplicationDraft, filled: Int) {
        var draft = self
        var filled = 0
        func fill(_ field: WritableKeyPath<ApplicationDraft, String>, with value: String?) {
            guard draft[keyPath: field].trimmed.isEmpty, let value = value?.trimmed.nilIfEmpty else { return }
            draft[keyPath: field] = value
            filled += 1
        }

        fill(\.roleTitle, with: details.roleTitle)
        fill(\.companyName, with: details.companyName)
        fill(\.level, with: details.roleTitle.flatMap(PostingMapping.level(fromTitle:)))
        fill(\.location, with: details.location)
        if draft.workMode == nil, let mode = details.workMode {
            draft.workMode = mode
            filled += 1
        }
        if draft.source == nil, let source = url.flatMap(PostingMapping.source(for:)) {
            draft.source = source
            filled += 1
        }
        // The salary fills as a whole, and only into an empty salary, so a
        // typed range never ends up with the posting's period or currency.
        let hasSalary = details.salaryMin != nil || details.salaryMax != nil
        if hasSalary && draft.salaryMin.trimmed.isEmpty && draft.salaryMax.trimmed.isEmpty {
            draft.salaryMin = details.salaryMin.map(String.init) ?? ""
            draft.salaryMax = details.salaryMax.map(String.init) ?? ""
            if let period = details.salaryPeriod { draft.salaryPeriod = period }
            if let currency = details.salaryCurrency?.uppercased(), Self.currencies.contains(currency) {
                draft.salaryCurrency = currency
            }
            filled += 1
        }
        if draft.jobUrl.trimmed.isEmpty, let url {
            draft.jobUrl = url.absoluteString
        }
        return (draft, filled)
    }
}
