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

    /// The name to credit for a posting, by its link: the hiring system or job
    /// board when it's a known one ("Greenhouse", "LinkedIn"), otherwise the
    /// site's own address without "www.".
    static func siteName(for url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        let known = [("greenhouse.io", "Greenhouse"), ("lever.co", "Lever"), ("ashbyhq.com", "Ashby"),
                     ("myworkdayjobs.com", "Workday"), ("smartrecruiters.com", "SmartRecruiters"),
                     ("workable.com", "Workable"), ("linkedin.com", "LinkedIn"), ("indeed.com", "Indeed"),
                     ("glassdoor.com", "Glassdoor"), ("wellfound.com", "Wellfound")]
        if let name = known.first(where: { on($0.0) })?.1 { return name }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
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

nonisolated extension ApplicationDraft {
    /// The currencies the form offers.
    static let currencies = ["USD", "CAD", "EUR", "GBP", "AUD", "JPY", "KRW", "INR", "SGD"]

    /// What a posting would set in this draft, field by field: new values
    /// for empty fields, and different values for filled ones. Fields that
    /// already match the posting are left out.
    func changes(from details: PostingDetails, url: URL?) -> [PostingChange] {
        var changes: [PostingChange] = []
        func add(_ field: PostingChange.Field, current: String, proposed: String?) {
            guard let proposed = proposed?.trimmed.nilIfEmpty,
                  proposed.lowercased() != current.trimmed.lowercased() else { return }
            changes.append(PostingChange(field: field, current: current.trimmed.nilIfEmpty, proposed: proposed))
        }
        add(.roleTitle, current: roleTitle, proposed: details.roleTitle)
        add(.companyName, current: companyName, proposed: details.companyName)
        add(.level, current: level, proposed: details.roleTitle.flatMap(PostingMapping.level(fromTitle:)))
        add(.location, current: location, proposed: details.location)
        add(.workMode, current: workMode?.title ?? "", proposed: details.workMode?.title)
        add(.source, current: source?.title ?? "", proposed: url.flatMap(PostingMapping.source(for:))?.title)
        if details.salaryMin != nil || details.salaryMax != nil {
            let proposed = applying([.salary], from: details, url: url)
            add(.salary, current: salaryText, proposed: proposed.salaryText)
        }
        return changes
    }

    /// This draft with the chosen fields set from the posting, whatever they held.
    func applying(_ fields: Set<PostingChange.Field>, from details: PostingDetails, url: URL?) -> ApplicationDraft {
        var draft = self
        for field in fields {
            switch field {
            case .roleTitle: details.roleTitle.map { draft.roleTitle = $0 }
            case .companyName: details.companyName.map { draft.companyName = $0 }
            case .level: details.roleTitle.flatMap(PostingMapping.level(fromTitle:)).map { draft.level = $0 }
            case .location: details.location.map { draft.location = $0 }
            case .workMode: details.workMode.map { draft.workMode = $0 }
            case .source: url.flatMap(PostingMapping.source(for:)).map { draft.source = $0 }
            case .salary:
                // The salary goes in whole, so a range never mixes in an old period or currency.
                guard details.salaryMin != nil || details.salaryMax != nil else { continue }
                draft.salaryMin = details.salaryMin.map(String.init) ?? ""
                draft.salaryMax = details.salaryMax.map(String.init) ?? ""
                if let period = details.salaryPeriod { draft.salaryPeriod = period }
                if let currency = details.salaryCurrency?.uppercased(), Self.currencies.contains(currency) {
                    draft.salaryCurrency = currency
                }
            }
        }
        if draft.jobUrl.trimmed.isEmpty, let url {
            draft.jobUrl = url.absoluteString
        }
        return draft
    }

    /// This draft with only its empty fields filled in from a posting, and
    /// how many were filled. Anything already typed is kept.
    func filling(with details: PostingDetails, from url: URL?) -> (draft: ApplicationDraft, filled: Int) {
        let fill = Set(changes(from: details, url: url).filter { !$0.replacesValue }.map(\.field))
        return (applying(fill, from: details, url: url), fill.count)
    }

    /// The salary as the form holds it, like "75645–94556 USD /yr", or empty.
    var salaryText: String {
        let min = salaryMin.trimmed, max = salaryMax.trimmed
        guard !min.isEmpty || !max.isEmpty else { return "" }
        let range = [min, max].filter { !$0.isEmpty }.joined(separator: "–")
        return "\(range) \(salaryCurrency) \(salaryPeriod.suffix)"
    }
}

/// One field a posting would set, with what the draft holds there now.
nonisolated struct PostingChange: Identifiable, Equatable, Sendable {
    enum Field: CaseIterable {
        case roleTitle, companyName, level, location, workMode, source, salary

        var title: String {
            switch self {
            case .roleTitle: "Job title"
            case .companyName: "Company"
            case .level: "Level"
            case .location: "Location"
            case .workMode: "Work mode"
            case .source: "Found via"
            case .salary: "Salary"
            }
        }
    }

    let field: Field
    /// Nil when the field is empty.
    let current: String?
    let proposed: String

    var id: Field { field }
    /// True when applying this would overwrite something already there.
    var replacesValue: Bool { current != nil }
}
