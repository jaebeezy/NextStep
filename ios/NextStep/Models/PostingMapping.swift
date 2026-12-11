import Foundation

/// What a job posting says about the job, as the model read it from the
/// page. Every field is optional: only what was found is set.
nonisolated struct PostingDetails: Equatable, Sendable {
    var roleTitle: String?
    var level: String?
    var companyName: String?
    var location: String?
    var workMode: WorkMode?
    /// Where the posting was found: the site it's on.
    var source: JobSource?
    var salaryMin: Int?
    var salaryMax: Int?
    var salaryCurrency: String?
    var salaryPeriod: SalaryPeriod?

    var isEmpty: Bool { self == PostingDetails() }

}

/// Small text helpers for reading postings. Pure, so they're unit-tested.
nonisolated enum PostingMapping {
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
        add(.level, current: level, proposed: details.level)
        add(.location, current: location, proposed: details.location)
        add(.workMode, current: workMode?.title ?? "", proposed: details.workMode?.title)
        add(.source, current: source?.title ?? "", proposed: details.source?.title)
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
            case .level: details.level.map { draft.level = $0 }
            case .location: details.location.map { draft.location = $0 }
            case .workMode: details.workMode.map { draft.workMode = $0 }
            case .source: details.source.map { draft.source = $0 }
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
