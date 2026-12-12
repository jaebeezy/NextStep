import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// The share sheet's entry point: finds the link in what was shared and
/// shows `ShareView` to add it.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let model = ShareModel(title: items.lazy.compactMap { $0.attributedContentText?.string.nilIfBlank }.first)
        let host = UIHostingController(rootView: ShareView(
            model: model,
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            },
            onAdd: { [weak self] url in
                SharedLinkInbox().add(url)
                self?.extensionContext?.completeRequest(returningItems: nil)
            }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        Task { model.link = await Self.findLink(in: items); model.isLoading = false }
    }

    /// A shared URL if there is one, else the first web link in shared text.
    private static func findLink(in items: [NSExtensionItem]) async -> URL? {
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL,
               url.scheme == "https" || url.scheme == "http" {
                return url
            }
        }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
               let url = SharedLinkInbox.firstWebLink(in: text) {
                return url
            }
        }
        return nil
    }
}

@Observable
final class ShareModel {
    /// The page's title, when the sharing app gives one (Safari does).
    let title: String?
    var link: URL?
    var isLoading = true

    init(title: String?) {
        self.title = title
    }
}

/// "Add to NextStep": the shared posting, and a note on what happens next.
struct ShareView: View {
    let model: ShareModel
    var onCancel: () -> Void
    var onAdd: (URL) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if model.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let link = model.link {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            if let title = model.title, title != link.absoluteString {
                                Text(title)
                                    .font(.headline)
                                    .lineLimit(3)
                            }
                            Text(link.host() ?? link.absoluteString)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } footer: {
                        Text("Open NextStep to finish: it reads the posting and fills in a new application for you to check.")
                    }
                } else {
                    ContentUnavailableView(
                        "No Link Found", systemImage: "link",
                        description: Text("Share a job posting's web page to add it to NextStep."))
                }
            }
            .navigationTitle("Add to NextStep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", systemImage: "checkmark") {
                        if let link = model.link { onAdd(link) }
                    }
                    .disabled(model.link == nil)
                }
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
