import SwiftUI

/// Edits a logged application with the same fields as the Add form. Saving
/// replaces its details, company and applied date in one database call.
struct EditApplicationView: View {
    @Environment(JobStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// The applied date can't move past the first later step on the timeline.
    let latestAppliedDate: Date
    private let original: ApplicationDraft

    @State private var draft: ApplicationDraft
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var confirmingDiscard = false
    @State private var failedSaves = 0
    @State private var glow = ReadingGlow.idle

    init(application: ApplicationSummary, latestAppliedDate: Date) {
        let draft = ApplicationDraft(application)
        original = draft
        _draft = State(initialValue: draft)
        self.latestAppliedDate = latestAppliedDate
    }

    private var hasEdits: Bool { draft != original }

    var body: some View {
        NavigationStack {
            Form {
                PostingLinkSection(draft: $draft,
                                   hint: "Add or change the posting link to update the details from it. You'll choose what to replace.",
                                   glow: $glow)
                ApplicationFormFields(draft: $draft, latestAppliedDate: latestAppliedDate,
                                      failedSaves: failedSaves, showsJobURL: false)
            }
            .navigationTitle("Edit Application")
            .inlineNavigationTitle()
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(hasEdits || isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if hasEdits { confirmingDiscard = true } else { dismiss() }
                    }
                    .disabled(isSaving)
                    .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark", action: save)
                            .disabled(!hasEdits)
                    }
                }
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
                try await store.updateApplication(draft.input)
                dismiss()
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

#Preview {
    let app = ApplicationSnapshot.sample.applications[0]
    EditApplicationView(application: app, latestAppliedDate: .now).previewDependencies()
}
