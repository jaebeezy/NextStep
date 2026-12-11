import Foundation

/// What the add or edit form is editing, before it becomes an `ApplicationInput`.
/// Codable so the add form's draft can be kept on the device between launches.
nonisolated struct ApplicationDraft: Equatable, Codable, Sendable {
    var roleTitle = ""
    var companyName = ""
    var appliedAt = Date.now
    var level = ""
    var location = ""
    var workMode: WorkMode?
    var source: JobSource?
    var salaryMin = ""
    var salaryMax = ""
    var salaryCurrency = "USD"
    var salaryPeriod: SalaryPeriod = .year
    var jobUrl = ""
    var notes = ""

    /// Fresh id per draft, so a retried save never creates a duplicate.
    var id = UUID()

    /// Digits only ("150,000" reads as 150000); nil if blank or too large for the database.
    var minValue: Int? { Int32(salaryMin.filter(\.isNumber)).map(Int.init) }
    var maxValue: Int? { Int32(salaryMax.filter(\.isNumber)).map(Int.init) }

    /// True once anything has been typed or picked, so clearing would lose work.
    var hasChanges: Bool {
        hasContent || !Calendar.current.isDateInToday(appliedAt)
    }

    /// Anything typed or picked, leaving out the applied date: a draft with
    /// nothing else in it isn't worth keeping.
    var hasContent: Bool {
        [roleTitle, companyName, level, location, salaryMin, salaryMax, jobUrl, notes]
            .contains { !$0.trimmed.isEmpty }
            || workMode != nil || source != nil
    }

    /// A field the form can point at when the draft can't be saved.
    enum Field: Hashable { case roleTitle, companyName, salaryMin, salaryMax }

    /// Something to fix before saving, shown under the field it's about.
    struct Issue: Equatable {
        let field: Field
        let message: String
    }

    /// Everything stopping a save, in form order. Empty means the draft can be saved.
    var issues: [Issue] {
        var issues: [Issue] = []
        if roleTitle.trimmed.isEmpty {
            issues.append(Issue(field: .roleTitle, message: "Enter the job title."))
        }
        if companyName.trimmed.isEmpty {
            issues.append(Issue(field: .companyName, message: "Enter the company."))
        }
        let wholeNumber = "Enter the salary as a whole number, like 150000."
        if !salaryMin.trimmed.isEmpty && minValue == nil {
            issues.append(Issue(field: .salaryMin, message: wholeNumber))
        } else if !salaryMax.trimmed.isEmpty && maxValue == nil {
            issues.append(Issue(field: .salaryMax, message: wholeNumber))
        } else if let min = minValue, let max = maxValue, min > max {
            issues.append(Issue(field: .salaryMax, message: "The salary minimum is higher than the maximum."))
        }
        return issues
    }

    var input: ApplicationInput {
        ApplicationInput(
            id: id,
            companyName: companyName.trimmed,
            roleTitle: roleTitle.trimmed,
            appliedAt: appliedAt,
            level: level.trimmed.nilIfEmpty,
            location: location.trimmed.nilIfEmpty,
            workMode: workMode,
            salaryMin: minValue,
            salaryMax: maxValue,
            salaryCurrency: salaryCurrency,
            salaryPeriod: salaryPeriod,
            jobUrl: jobUrl.trimmed.nilIfEmpty,
            source: source,
            notes: notes.trimmed.nilIfEmpty
        )
    }
}

nonisolated extension ApplicationDraft {
    /// Up to three earlier values that start with `text`, ignoring case and
    /// surrounding spaces. Nothing until something is typed, and never the
    /// value that's already typed in full.
    static func suggestions(for text: String, from values: [String]) -> [String] {
        let query = text.trimmed.lowercased()
        guard !query.isEmpty else { return [] }
        var seen = Set<String>()
        let matches = values.map(\.trimmed).filter {
            let key = $0.lowercased()
            // "Apple" and "apple " are the same value: keep the first spelling.
            return key.hasPrefix(query) && key != query && seen.insert(key).inserted
        }
        return Array(matches.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(3))
    }

    /// The edit form starts from what was saved.
    init(_ app: ApplicationSummary) {
        self.init()
        id = app.id
        roleTitle = app.roleTitle
        companyName = app.companyName
        appliedAt = app.appliedAt ?? app.createdAt
        level = app.level ?? ""
        location = app.location ?? ""
        workMode = app.workMode
        source = app.source
        salaryMin = app.salaryMin.map(String.init) ?? ""
        salaryMax = app.salaryMax.map(String.init) ?? ""
        salaryCurrency = app.salaryCurrency
        salaryPeriod = app.salaryPeriod
        jobUrl = app.jobUrl ?? ""
        notes = app.notes ?? ""
    }
}

nonisolated extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
