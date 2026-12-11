import SwiftUI

/// The posting link, first in the Add and Edit forms. Pasting or entering a
/// link reads the posting with Apple's on-device model and fills in the form:
///
/// - Empty fields fill straight away.
/// - If the posting differs from something already there, a sheet lists each
///   change so the user picks what to replace.
///
/// Either way, Undo puts the form back as it was.
struct PostingLinkSection: View {
    @Binding var draft: ApplicationDraft
    /// The line under the link before anything's been read.
    var hint: String
    /// Scroll target on the section's header.
    var headerID: String?

    @State private var status = Status.idle
    @State private var review: PostingReview?

    @Environment(\.postingImporter) private var importer

    /// Where reading the link stands, for the line under it.
    private enum Status {
        case idle
        case loading
        /// `previous` is the draft from before, for Undo.
        case filled(count: Int, replaced: Bool, site: String?, previous: ApplicationDraft)
        case upToDate(site: String?)
        case nothingFound
        case failed(String)
        /// Reading needs Apple Intelligence; not an error the user made.
        case needsAppleIntelligence(String)
    }

    var body: some View {
        Section {
            HStack {
                TextField("Job posting link", text: $draft.jobUrl)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(readLink)
                if case .loading = status {
                    ProgressView()
                } else if draft.jobUrl.trimmed.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        guard let link = strings.first?.trimmed.nilIfEmpty else { return }
                        draft.jobUrl = link
                        readLink()
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                } else {
                    Button("Clear link", systemImage: "xmark.circle.fill") {
                        draft.jobUrl = ""
                        status = .idle
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.tertiary)
                    Button("Fill from link", systemImage: "wand.and.sparkles", action: readLink)
                        .labelStyle(.iconOnly)
                }
            }
            // Two buttons in one row: without this, a tap anywhere fires both.
            .buttonStyle(.borderless)
            .sheet(item: $review) { review in
                PostingReviewSheet(review: review) { fields in
                    apply(fields, from: review)
                }
            }
        } header: {
            Text("Posting").id(headerID)
        } footer: {
            footer
        }
        // Load the model while the user finds a link, so reading starts sooner.
        .task { importer.prewarm() }
    }

    @ViewBuilder
    private var footer: some View {
        switch status {
        case .idle:
            Text(hint)
        case .loading:
            Text("Reading the posting…")
        case let .filled(count, replaced, site, previous):
            HStack(alignment: .firstTextBaseline) {
                let fields = count == 1 ? "1 field" : "\(count) fields"
                let verb = replaced ? "Updated" : "Filled"
                Text(site.map { "\(verb) \(fields) from \($0)." } ?? "\(verb) \(fields) from the page.")
                Spacer()
                Button("Undo") {
                    UIApplication.shared.endEditing()
                    draft = previous
                    status = .idle
                }
                .font(.footnote.bold())
            }
        case let .upToDate(site):
            Text(site.map { "Everything already matches the posting on \($0)." }
                 ?? "Everything already matches the posting.")
        case .nothingFound:
            Text("Couldn't read the details from this page. Fill in the rest below.")
        case let .failed(message):
            Text(message).foregroundStyle(.red)
        case let .needsAppleIntelligence(message):
            Label(message, systemImage: "apple.intelligence")
        }
    }

    private func readLink() {
        let link = draft.jobUrl.trimmed
        guard !link.isEmpty else { return }
        // A link copied without its scheme ("jobs.lever.co/…") still works.
        let withScheme = link.contains("://") ? link : "https://" + link
        guard let url = URL(string: withScheme) else {
            status = .failed(JobPostingImportError.notAWebLink.localizedDescription)
            return
        }
        UIApplication.shared.endEditing()
        draft.jobUrl = url.absoluteString
        status = .loading
        Task {
            do {
                let posting = try await importer.details(for: url)
                let changes = draft.changes(from: posting.details, url: url)
                if posting.details.isEmpty {
                    // Nothing read from the page; the link itself can still set Found via.
                    fillEmptyFields(from: PostingDetails(), url: url, site: nil, emptyStatus: .nothingFound)
                } else if changes.isEmpty {
                    status = .upToDate(site: posting.siteName)
                } else if changes.contains(where: \.replacesValue) {
                    status = .idle
                    review = PostingReview(url: url, details: posting.details,
                                           siteName: posting.siteName, changes: changes)
                } else {
                    fillEmptyFields(from: posting.details, url: url, site: posting.siteName,
                                    emptyStatus: .nothingFound)
                }
            } catch let error as JobPostingImportError {
                if case .needsAppleIntelligence = error {
                    // The link itself can still set Found via.
                    fillEmptyFields(from: PostingDetails(), url: url, site: nil,
                                    emptyStatus: .needsAppleIntelligence(error.localizedDescription))
                } else {
                    failed(error, url: url)
                }
            } catch {
                failed(error, url: url)
            }
        }
    }

    private func failed(_ error: any Error, url: URL) {
        // LinkedIn, Indeed and other job boards turn away apps that aren't
        // signed in, so their pages may not load here. The link still says
        // where the job was found.
        if let source = PostingMapping.source(for: url), source != .companySite {
            fillEmptyFields(from: PostingDetails(), url: url, site: nil, emptyStatus: .nothingFound)
        } else {
            status = .failed(error.localizedDescription)
        }
    }

    private func fillEmptyFields(from details: PostingDetails, url: URL, site: String?, emptyStatus: Status) {
        let previous = draft
        let (filled, count) = draft.filling(with: details, from: url)
        withAnimation {
            draft = filled
            status = count > 0 && !details.isEmpty
                ? .filled(count: count, replaced: false, site: site, previous: previous)
                : emptyStatus
        }
    }

    private func apply(_ fields: Set<PostingChange.Field>, from review: PostingReview) {
        let previous = draft
        let replaced = review.changes.contains { fields.contains($0.field) && $0.replacesValue }
        withAnimation {
            draft = draft.applying(fields, from: review.details, url: review.url)
            status = .filled(count: fields.count, replaced: replaced, site: review.siteName, previous: previous)
        }
    }
}

/// A posting that differs from what the form holds, waiting on the user.
private struct PostingReview: Identifiable {
    let id = UUID()
    let url: URL
    let details: PostingDetails
    let siteName: String?
    let changes: [PostingChange]
}

/// Lists what the posting would change, one switch per field, so the user
/// keeps what they want and replaces the rest.
private struct PostingReviewSheet: View {
    let review: PostingReview
    var onApply: (Set<PostingChange.Field>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<PostingChange.Field>

    init(review: PostingReview, onApply: @escaping (Set<PostingChange.Field>) -> Void) {
        self.review = review
        self.onApply = onApply
        _selected = State(initialValue: Set(review.changes.map(\.field)))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(review.changes) { change in
                        Toggle(isOn: binding(for: change.field)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(change.field.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(change.proposed)
                                if let current = change.current {
                                    Text("Replaces \(current)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Turn off anything you want to keep as it is.")
                }
            }
            .navigationTitle(review.siteName.map { "Update from \($0)" } ?? "Update from Posting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", systemImage: "checkmark") {
                        onApply(selected)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func binding(for field: PostingChange.Field) -> Binding<Bool> {
        Binding(get: { selected.contains(field) },
                set: { isOn in if isOn { selected.insert(field) } else { selected.remove(field) } })
    }
}
