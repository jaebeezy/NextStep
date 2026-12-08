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

    var problem: String? {
        if roleTitle.trimmed.isEmpty { return "Enter the job title." }
        if companyName.trimmed.isEmpty { return "Enter the company." }
        if (!salaryMin.trimmed.isEmpty && minValue == nil) || (!salaryMax.trimmed.isEmpty && maxValue == nil) {
            return "Enter the salary as a whole number, like 150000."
        }
        if let min = minValue, let max = maxValue, min > max {
            return "The salary minimum is higher than the maximum."
        }
        return nil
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

    var body: some View {
        NavigationStack {
          ScrollViewReader { proxy in
            Form {
                ApplicationFormFields(draft: $draft, topID: Self.topID)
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
                        Button("Save", systemImage: "checkmark", action: save)
                            .disabled(draft.roleTitle.trimmed.isEmpty || draft.companyName.trimmed.isEmpty)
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
    }

    private func save() {
        if let problem = draft.problem {
            saveError = problem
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

    private static let currencies = ["USD", "CAD", "EUR", "GBP", "AUD", "JPY", "KRW", "INR", "SGD"]

    /// Companies already used, for one-tap reuse.
    private var companySuggestions: [String] {
        let query = draft.companyName.trimmed.lowercased()
        guard !query.isEmpty else { return [] }
        let names = Set(store.applications.map(\.companyName))
        return names
            .filter { $0.lowercased().hasPrefix(query) && $0.lowercased() != query }
            .sorted()
            .prefix(3)
            .map { $0 }
    }

    var body: some View {
        Section {
            TextField("Job title", text: $draft.roleTitle)
                .textInputAutocapitalization(.words)
            TextField("Company", text: $draft.companyName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
            ForEach(companySuggestions, id: \.self) { name in
                Button {
                    draft.companyName = name
                } label: {
                    Label(name, systemImage: "building.2")
                }
            }
            CustomClosableDatePicker(title: "Applied", selection: $draft.appliedAt, range: ...latestAppliedDate)
        } header: {
            Text("Role").id(topID)
        }

        Section("Details") {
            TextField("Level (e.g. Senior, New grad)", text: $draft.level)
            TextField("Location", text: $draft.location)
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
            HStack {
                TextField("Min", text: $draft.salaryMin)
                    .keyboardType(.numberPad)
                Text("–").foregroundStyle(.secondary)
                TextField("Max", text: $draft.salaryMax)
                    .keyboardType(.numberPad)
            }
            // The separator otherwise starts at the Max field, so it looks
            // like only Max is underlined.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Picker("Per", selection: $draft.salaryPeriod) {
                ForEach(SalaryPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Currency", selection: $draft.salaryCurrency) {
                ForEach(Self.currencies, id: \.self) { Text($0).tag($0) }
            }
        } header: {
            Text("Salary")
        } footer: {
            Text("Leave blank if the posting didn't list one.")
        }

        Section("Posting") {
            TextField("Job posting URL", text: $draft.jobUrl)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .lineLimit(3...8)
        }
    }
}

extension ApplicationDraft {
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
