import SwiftUI

/// The New Application sheet, opened from the Applications list. It edits
/// the saved draft directly, so closing it, or iOS ending the app, keeps what
/// was typed; saving or Clear starts a fresh one.
struct AddApplicationView: View {
    @Environment(JobStore.self) private var store
    @Environment(ApplicationDraftStore.self) private var drafts
    @Environment(\.dismiss) private var dismiss

    @State private var isSaving = false
    @State private var saveError: String?
    @State private var confirmingClear = false
    @State private var failedSaves = 0
    /// Bumped by each clear, so the link row starts over too.
    @State private var formGeneration = 0
    @State private var glow = ReadingGlow.idle

    var body: some View {
        @Bindable var drafts = drafts
        NavigationStack {
            Form {
                PostingLinkSection(draft: $drafts.draft, hint: Self.linkHint, readNow: $drafts.readsLinkOnOpen,
                                   glow: $glow)
                    .id(formGeneration)
                ApplicationFormFields(draft: $drafts.draft, failedSaves: failedSaves, showsJobURL: false)
                if drafts.draft.hasContent {
                    Section {
                        Button("Clear Form", role: .destructive) {
                            // Put the keyboard away now, so confirming only has to swap the values.
                            endTextEditing()
                            confirmingClear = true
                        }
                        .frame(maxWidth: .infinity)
                    } footer: {
                        Text("Your draft is kept if you close this form, even if the app closes.")
                    }
                }
            }
            .navigationTitle("New Application")
            .inlineNavigationTitle()
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Closing keeps the draft for next time.
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        // Always tappable: a save with blanks points at them instead.
                        Button("Save", systemImage: "checkmark", action: save)
                    }
                }
            }
            // A bottom sheet, not .confirmationDialog: on iOS 26 the dialog is a popover
            // that shrinks back into its anchor, and the form behind doesn't show the
            // cleared fields until that animation ends, about a second later.
            .sheet(isPresented: $confirmingClear) {
                ClearConfirmationSheet {
                    clear()
                    confirmingClear = false
                }
                .macSheetSize(width: 340)
            }
            .alert("Couldn't save", isPresented: Binding(get: { saveError != nil },
                                                         set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
        .intelligenceGlow(glow)
    }

    /// Ends editing first: a field being edited keeps showing its old text otherwise.
    private func clear() {
        endTextEditing()
        drafts.discard()
        failedSaves = 0
        formGeneration += 1
    }

    private static let linkHint =
        "Paste a job posting link and Apple Intelligence fills in the form, right on your \(deviceName)."

    private func save() {
        // End editing first: a field still being edited writes its text back into
        // the draft as the sheet closes, after the draft has been discarded.
        endTextEditing()
        // Problems with what was typed show on the form; the alert is for the server.
        guard drafts.draft.issues.isEmpty else {
            failedSaves += 1
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.logApplication(drafts.draft.input)
                // Played here, not with .sensoryFeedback: the sheet is on its way out.
                #if os(iOS)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                #endif
                drafts.discard()
                dismiss()
            } catch {
                // The draft stays, on screen and on the device, to try again.
                saveError = error.localizedDescription
            }
        }
    }
}

/// Asks before throwing away what's been typed into the New Application form.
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
        #if os(macOS)
        .padding(.vertical, 24)
        #endif
        .presentationDetents([.height(230)])
    }
}

/// The application form's sections, shared by the New Application and Edit sheets.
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
    /// The add and edit forms show the link first, where it fills the form, instead.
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
                    .wordsField()
                    .focused($focused, equals: .roleTitle)
                issueMessage(for: .roleTitle)
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField("Company", text: $draft.companyName)
                    .wordsField()
                    .autocorrectionDisabled()
                    .focused($focused, equals: .companyName)
                issueMessage(for: .companyName)
            }
            suggestionRows(for: $draft.companyName, from: { $0.companyName }, systemImage: "building.2")
            CustomClosableDatePicker(title: "Applied", selection: $draft.appliedAt, range: ...latestAppliedDate)
        } header: {
            Text("Role").id(topID ?? "role")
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
                        .numberField()
                        .focused($focused, equals: .salaryMin)
                    Text("–").foregroundStyle(.secondary)
                    TextField("Max", text: $draft.salaryMax)
                        .numberField()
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
                    .linkField()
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

#Preview {
    AddApplicationView().previewDependencies()
}
