import Foundation
import Observation

/// The add form's draft, kept on the device as it's typed. Closing the form
/// keeps it, and so does iOS ending the app in the background, so the user
/// can pick up where they left off. Saving the application, Clear, or
/// signing out throws it away.
@Observable
final class ApplicationDraftStore {
    var draft: ApplicationDraft {
        didSet { if draft != oldValue { persist() } }
    }

    /// Set when the draft starts from a shared link, so the form reads the
    /// posting as soon as it opens. Not kept between launches.
    var readsLinkOnOpen = false

    @ObservationIgnored private let storage: DraftStorage

    /// Starts from the saved draft, if there is one with anything in it.
    init(storage: DraftStorage) {
        self.storage = storage
        if let saved = storage.load(), saved.hasContent {
            draft = saved
        } else {
            draft = ApplicationDraft()
            storage.remove()
        }
    }

    /// A fresh draft, with a new id, and nothing left on the device.
    func discard() {
        draft = ApplicationDraft()
        storage.remove()
    }

    /// A fresh draft holding a link shared from another app, to be read
    /// when the form opens.
    func start(from link: URL) {
        var draft = ApplicationDraft()
        draft.jobUrl = link.absoluteString
        self.draft = draft
        readsLinkOnOpen = true
    }

    private func persist() {
        if draft.hasContent { storage.save(draft) } else { storage.remove() }
    }
}

/// Where the draft is kept between launches.
protocol DraftStorage: AnyObject {
    func load() -> ApplicationDraft?
    func save(_ draft: ApplicationDraft)
    func remove()
}

/// The draft as JSON under one key in the app's own defaults, which stay on
/// this device. A draft that no longer decodes (after a model change) reads
/// as no draft.
final class UserDefaultsDraftStorage: DraftStorage {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "addApplicationDraft") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> ApplicationDraft? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ApplicationDraft.self, from: $0) }
    }

    func save(_ draft: ApplicationDraft) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: key)
    }

    func remove() {
        defaults.removeObject(forKey: key)
    }
}

/// Keeps the draft in memory only: for previews and tests.
final class InMemoryDraftStorage: DraftStorage {
    private(set) var saved: ApplicationDraft?

    init(_ saved: ApplicationDraft? = nil) {
        self.saved = saved
    }

    func load() -> ApplicationDraft? { saved }
    func save(_ draft: ApplicationDraft) { saved = draft }
    func remove() { saved = nil }
}
