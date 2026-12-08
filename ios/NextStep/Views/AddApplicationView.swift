import SwiftUI

/// What the add or edit form is editing, before it becomes an `ApplicationInput`.
struct ApplicationDraft: Equatable {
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
        [roleTitle, companyName, level, location, salaryMin, salaryMax, jobUrl, notes]
            .contains { !$0.trimmed.isEmpty }
            || workMode != nil || source != nil
            || !Calendar.current.isDateInToday(appliedAt)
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

struct AddApplicationView: View {
    @Environment(JobStore.self) private var store
    var onSaved: () -> Void

    @State private var draft = ApplicationDraft()
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var savedCount = 0
    @State private var confirmingClear = false
    @State private var failedSaves = 0
    @State private var importState = ImportState.idle

    private let importer: any JobPostingImporting = JobPostingImporter()

    var body: some View {
        NavigationStack {
          ScrollViewReader { proxy in
            Form {
                postingLinkSection
                ApplicationFormFields(draft: $draft, failedSaves: failedSaves, showsJobURL: false)
            }
            .navigationTitle("New Application")
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: savedCount) { withAnimation { proxy.scrollTo(Self.topID, anchor: .top) } }
            .accountButton()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        // Always tappable: a save with blanks points at them instead.
                        Button("Save", systemImage: "checkmark", action: save)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear", systemImage: "xmark") {
                        // Put the keyboard away now, so confirming only has to swap the values.
                        UIApplication.shared.endEditing()
                        if draft.hasChanges { confirmingClear = true } else { reset() }
                    }
                }
            }
            // A bottom sheet, not .confirmationDialog: on iOS 26 the dialog is a popover
            // that shrinks back into its anchor, and the form behind doesn't show the
            // cleared fields until that animation ends, about a second later.
            .sheet(isPresented: $confirmingClear) {
                ClearConfirmationSheet {
                    reset()
                    confirmingClear = false
                }
            }
            .sensoryFeedback(.success, trigger: savedCount)
            .alert("Couldn't save", isPresented: Binding(get: { saveError != nil },
                                                         set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
          }
        }
    }

    private static let topID = "top"

    /// Ends editing first: a field being edited keeps showing its old text otherwise.
    private func reset() {
        UIApplication.shared.endEditing()
        draft = ApplicationDraft()
        failedSaves = 0
        importState = .idle
    }

    // MARK: Filling from a posting link

    /// Where reading the posting link stands, for the line under it.
    private enum ImportState {
        case idle
        case loading
        /// Filled `count` fields; `previous` is the draft from before, for Undo.
        case filled(count: Int, site: String?, previous: ApplicationDraft)
        case nothingFound
        case failed(String)
    }

    /// The posting link, first in the form: paste or type it, and the form
    /// fills in what the page says.
    private var postingLinkSection: some View {
        Section {
            HStack {
                TextField("Job posting link", text: $draft.jobUrl)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { fillFromLink() }
                if case .loading = importState {
                    ProgressView()
                } else if draft.jobUrl.trimmed.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        guard let link = strings.first?.trimmed.nilIfEmpty else { return }
                        draft.jobUrl = link
                        fillFromLink()
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                } else {
                    Button("Fill", systemImage: "wand.and.sparkles", action: fillFromLink)
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Fill from link")
                }
            }
        } header: {
            Text("Posting").id(Self.topID)
        } footer: {
            importFooter
        }
    }

    @ViewBuilder
    private var importFooter: some View {
        switch importState {
        case .idle, .loading:
            Text("Paste a job posting link to fill in the form. Works best with Greenhouse, Lever, Ashby and company career pages.")
        case let .filled(count, site, previous):
            HStack(alignment: .firstTextBaseline) {
                let fields = count == 1 ? "1 field" : "\(count) fields"
                Text(site.map { "Filled \(fields) from \($0)." } ?? "Filled \(fields) from the page.")
                Spacer()
                Button("Undo") {
                    UIApplication.shared.endEditing()
                    draft = previous
                    importState = .idle
                }
                .font(.footnote.bold())
            }
        case .nothingFound:
            Text("Couldn't read the details from this page. Fill in the rest below.")
        case let .failed(message):
            Text(message).foregroundStyle(.red)
        }
    }

    private func fillFromLink() {
        let link = draft.jobUrl.trimmed
        guard !link.isEmpty else { return }
        // A link copied without its scheme ("jobs.lever.co/…") still works.
        let withScheme = link.contains("://") ? link : "https://" + link
        guard let url = URL(string: withScheme) else {
            importState = .failed(JobPostingImportError.notAWebLink.localizedDescription)
            return
        }
        UIApplication.shared.endEditing()
        importState = .loading
        Task {
            do {
                let posting = try await importer.details(for: url)
                let previous = draft
                let (filledDraft, count) = draft.filling(with: posting.details, from: url)
                withAnimation {
                    draft = filledDraft
                    draft.jobUrl = url.absoluteString
                    importState = count > 0 && !posting.details.isEmpty
                        ? .filled(count: count, site: posting.siteName, previous: previous)
                        : .nothingFound
                }
            } catch {
                // LinkedIn, Indeed and other job boards turn away apps that
                // aren't signed in, so their pages never load here. The link
                // still says where the job was found.
                if let source = PostingMapping.source(for: url), source != .companySite {
                    draft = draft.filling(with: PostingDetails(), from: url).draft
                    draft.jobUrl = url.absoluteString
                    importState = .nothingFound
                } else {
                    importState = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func save() {
        // Problems with what was typed show on the form; the alert is for the server.
        guard draft.issues.isEmpty else {
            failedSaves += 1
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.logApplication(draft.input)
                reset()
                savedCount += 1
                onSaved()
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

/// Asks before throwing away what's been typed into the Add form.
private struct ClearConfirmationSheet: View {
    var onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Text("Clear this application?")
                .font(.headline)
            Text("Everything you've entered will be removed.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            VStack(spacing: 8) {
                Button("Clear Form", action: onClear)
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            .buttonSizing(.flexible)
            .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .presentationDetents([.height(230)])
    }
}

/// The application form's sections, shared by the Add tab and the Edit sheet.
struct ApplicationFormFields: View {
    @Environment(JobStore.self) private var store
    @Binding var draft: ApplicationDraft
    /// Scroll target on the first section's header.
    var topID: String? = nil
    /// The applied date can't be in the future, or (when editing) after the
    /// first later step on the timeline.
    var latestAppliedDate: Date = .now
    /// Bumped by each save stopped by `draft.issues`: from then on each issue
    /// shows in red under its field, and the first one's field takes focus.
    var failedSaves = 0
    /// The Add tab shows the link first, where it fills the form, instead.
    var showsJobURL = true

    @FocusState private var focused: ApplicationDraft.Field?

    /// Values already used in a field, for one-tap reuse while typing in it.
    private func suggestions(for text: String, from value: (ApplicationSummary) -> String?) -> [String] {
        ApplicationDraft.suggestions(for: text, from: store.applications.compactMap(value))
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Job title", text: $draft.roleTitle)
                    .textInputAutocapitalization(.words)
                    .focused($focused, equals: .roleTitle)
                issueMessage(for: .roleTitle)
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField("Company", text: $draft.companyName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .companyName)
                issueMessage(for: .companyName)
            }
            suggestionRows(for: $draft.companyName, from: { $0.companyName }, systemImage: "building.2")
            CustomClosableDatePicker(title: "Applied", selection: $draft.appliedAt, range: ...latestAppliedDate)
        } header: {
            Text("Role").id(topID)
        } footer: {
            Text("Job title and company are required.")
        }
        .onChange(of: failedSaves) {
            if failedSaves > 0 { focused = draft.issues.first?.field }
        }
        .sensoryFeedback(.error, trigger: failedSaves) { _, new in new > 0 }

        Section("Details") {
            TextField("Level (e.g. Senior, New grad)", text: $draft.level)
            suggestionRows(for: $draft.level, from: \.level, systemImage: "stairs")
            TextField("Location", text: $draft.location)
            suggestionRows(for: $draft.location, from: \.location, systemImage: "mappin.and.ellipse")
            Picker("Work mode", selection: $draft.workMode) {
                Text("Not set").tag(WorkMode?.none)
                ForEach(WorkMode.allCases) { Text($0.title).tag(Optional($0)) }
            }
            Picker("Found via", selection: $draft.source) {
                Text("Not set").tag(JobSource?.none)
                ForEach(JobSource.allCases) { Text($0.title).tag(Optional($0)) }
            }
        }

        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Min", text: $draft.salaryMin)
                        .keyboardType(.numberPad)
                        .focused($focused, equals: .salaryMin)
                    Text("–").foregroundStyle(.secondary)
                    TextField("Max", text: $draft.salaryMax)
                        .keyboardType(.numberPad)
                        .focused($focused, equals: .salaryMax)
                }
                // Min and Max share this row, so either one's problem shows under both.
                issueMessage(for: .salaryMin)
                issueMessage(for: .salaryMax)
            }
            // The separator otherwise starts at the Max field, so it looks
            // like only Max is underlined.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Picker("Per", selection: $draft.salaryPeriod) {
                ForEach(SalaryPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Currency", selection: $draft.salaryCurrency) {
                ForEach(ApplicationDraft.currencies, id: \.self) { Text($0).tag($0) }
            }
        } header: {
            Text("Salary")
        } footer: {
            Text("Leave blank if the posting didn't list one.")
        }

        Section(showsJobURL ? "Posting" : "Notes") {
            if showsJobURL {
                TextField("Job posting URL", text: $draft.jobUrl)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .lineLimit(3...8)
        }
    }

    /// Earlier values that start with what's typed, shown as rows under the field.
    /// Tapping one fills it in.
    private func suggestionRows(for text: Binding<String>, from value: @escaping (ApplicationSummary) -> String?,
                                systemImage: String) -> some View {
        ForEach(suggestions(for: text.wrappedValue, from: value), id: \.self) { value in
            Button {
                text.wrappedValue = value
            } label: {
                Label(value, systemImage: systemImage)
            }
        }
    }

    /// A field's issue, once a save has been stopped. It updates as the user
    /// types, so it goes away as soon as the field is fixed.
    private func shownIssue(for field: ApplicationDraft.Field) -> String? {
        guard failedSaves > 0 else { return nil }
        return draft.issues.first { $0.field == field }?.message
    }

    @ViewBuilder
    private func issueMessage(for field: ApplicationDraft.Field) -> some View {
        if let message = shownIssue(for: field) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }
}

extension ApplicationDraft {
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

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
