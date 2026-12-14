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
    /// Set to read the link straight away, as when it was shared from
    /// another app; reset once reading starts.
    var readNow: Binding<Bool> = .constant(false)
    /// Kept up to date with reading, for the form's `intelligenceGlow`.
    var glow: Binding<ReadingGlow> = .constant(.idle)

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
                    .linkField()
                    .submitLabel(.go)
                    .onSubmit(readLink)
                if case .loading = status {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.linearGradient(colors: [.blue, .purple, .pink],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                        .symbolEffect(.breathe)
                        .accessibilityLabel("Reading the posting")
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
            // On the row, not the Section: a Section's onChange doesn't fire in a Form.
            .onChange(of: glowState) { _, state in glow.wrappedValue = state }
            .sheet(item: $review) { review in
                PostingReviewSheet(review: review) { fields in
                    apply(fields, from: review)
                }
                .macSheetSize(width: 460, height: 440)
            }
        } header: {
            Text("Posting").id(headerID ?? "posting")
        } footer: {
            footer
        }
        // Load the model while the user finds a link, so reading starts sooner.
        .task { importer.prewarm() }
        .task(id: readNow.wrappedValue) {
            guard readNow.wrappedValue else { return }
            readNow.wrappedValue = false
            readLink()
        }
    }

    private var glowState: ReadingGlow {
        switch status {
        case .loading: .reading
        case .filled: .filled
        default: .idle
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch status {
        case .idle:
            Text(hint)
        case .loading:
            ShimmeringText(text: "Reading the posting…")
        case let .filled(count, replaced, site, previous):
            HStack(alignment: .firstTextBaseline) {
                let fields = count == 1 ? "1 field" : "\(count) fields"
                let verb = replaced ? "Updated" : "Filled"
                Text(site.map { "\(verb) \(fields) from \($0)." } ?? "\(verb) \(fields) from the page.")
                Spacer()
                Button("Undo") {
                    endTextEditing()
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
        endTextEditing()
        draft.jobUrl = url.absoluteString
        status = .loading
        Task {
            do {
                let posting = try await importer.details(for: url)
                let changes = draft.changes(from: posting.details, url: url)
                if posting.details.isEmpty {
                    status = .nothingFound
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
                    status = .needsAppleIntelligence(error.localizedDescription)
                } else {
                    status = .failed(error.localizedDescription)
                }
            } catch {
                status = .failed(error.localizedDescription)
            }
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
            .inlineNavigationTitle()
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
