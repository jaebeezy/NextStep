import Foundation

/// Turns a loaded page into the text the model reads. The model's context
/// window is small, so the page is cleaned and cut down, keeping what a
/// posting's details are made of: the top of the page, and every line about pay.
/// Pure, so it's unit-tested.
nonisolated enum PostingText {
    /// A page ready for the model.
    struct Source: Equatable {
        /// Title, the posting's schema.org data, then the visible text, one
        /// entry per line, cleaned.
        var lines: [String]
        /// Everything, lowercased with spaces tidied, for checking the
        /// model's answers against what the page says.
        var searchText: String
    }

    static func source(of page: PageText) -> Source {
        var lines: [String] = []
        if let title = PostingMapping.cleaned(page.title) { lines.append(title) }
        lines += page.structuredData.compactMap(compactJobPosting(fromJSON:))
        lines += page.text.components(separatedBy: .newlines).compactMap(PostingMapping.cleaned)
            .filter { !isNoise($0) }

        // Drop repeats (menus and footers often show twice), keeping the first.
        var seen = Set<String>()
        lines = lines.filter { seen.insert($0.lowercased()).inserted }
        return Source(lines: lines, searchText: searchable(lines.joined(separator: "\n")))
    }

    /// The lines that fit in `budget` characters, in page order: pay lines
    /// first (up to half the budget), then everything else from the top.
    static func trimmed(_ lines: [String], toCharacters budget: Int) -> String {
        var kept = Set<Int>()
        var used = 0
        func keep(_ index: Int, limit: Int) {
            let cost = lines[index].count + 1
            guard !kept.contains(index), used + cost <= limit else { return }
            kept.insert(index)
            used += cost
        }
        for index in lines.indices where isAboutPay(lines[index]) { keep(index, limit: budget / 2) }
        for index in lines.indices { keep(index, limit: budget) }

        let text = lines.indices.filter(kept.contains).map { lines[$0] }.joined(separator: "\n")
        // A first line too long to fit on its own still gives its beginning.
        return text.isEmpty ? String((lines.first ?? "").prefix(budget)) : text
    }

    /// Lowercased with runs of spaces made single, for loose matching.
    static func searchable(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Lines

    /// Lines that are only page furniture: buttons, menus, cookie banners.
    static func isNoise(_ line: String) -> Bool {
        let key = line.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return key.count < 2 || noise.contains(key)
    }

    private static let noise: Set<String> = [
        "apply", "apply now", "apply for this job", "apply for this position", "easy apply",
        "sign in", "log in", "login", "sign up", "join now", "register", "menu", "close", "back",
        "share", "share this job", "save", "save job", "saved", "copy link", "print",
        "skip to main content", "skip to content", "skip navigation", "home", "search", "search jobs",
        "accept", "accept all", "accept cookies", "reject all", "decline", "cookie settings",
        "manage cookies", "cookie preferences", "privacy policy", "terms of use", "terms of service",
        "view all jobs", "see all jobs", "back to jobs", "all jobs", "careers", "next", "previous",
    ]

    /// Lines that talk about pay, kept even from far down a long page.
    static func isAboutPay(_ line: String) -> Bool {
        let key = line.lowercased()
        let words = ["salary", "compensation", "pay range", "pay rate", "base pay", "wage",
                     "per hour", "/hr", "per year", "/yr", "annually"]
        let currencies = ["$", "€", "£", "¥", "₩", "₹", "usd", "cad", "eur", "gbp", "aud"]
        return words.contains(where: key.contains)
            || (currencies.contains(where: key.contains) && key.contains(where: \.isNumber))
    }

    // MARK: schema.org

    /// The page's JSON-LD `JobPosting`, without its long description, as one
    /// line of compact JSON. Nil for any other kind of JSON-LD.
    static func compactJobPosting(fromJSON text: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
              let posting = findJobPosting(in: json) else { return nil }
        let keys = ["title", "hiringOrganization", "jobLocation", "jobLocationType",
                    "applicantLocationRequirements", "baseSalary", "estimatedSalary", "employmentType"]
        var kept = posting.filter { keys.contains($0.key) }
        // The organisation's name is what matters, not its logo and links.
        if let organization = kept["hiringOrganization"] as? [String: Any], let name = organization["name"] {
            kept["hiringOrganization"] = ["name": name]
        }
        guard !kept.isEmpty, JSONSerialization.isValidJSONObject(kept),
              let data = try? JSONSerialization.data(withJSONObject: kept, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        return "JobPosting data: " + String(decoding: data, as: UTF8.self)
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
        return object["@graph"].flatMap(findJobPosting(in:))
    }
}
