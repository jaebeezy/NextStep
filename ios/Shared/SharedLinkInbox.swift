import Foundation

/// Links shared to NextStep from other apps' share sheets, waiting for the
/// app to open them. The share extension adds to it; the app takes them one
/// at a time into the New Application form.
///
/// Kept in the App Group's defaults, the one place both the app and the
/// extension can read. Holds only links, oldest first.
nonisolated struct SharedLinkInbox: Sendable {
    /// The App Group both targets have in their entitlements.
    static let appGroup = "group.com.jaeyoung.NextStep"
    /// Enough for a browsing session; the oldest go first past this.
    static let limit = 20

    private let suiteName: String?
    private let key: String

    /// `suiteName` nil is the app's standard defaults: for tests, with their own key.
    init(suiteName: String? = SharedLinkInbox.appGroup, key: String = "sharedLinks") {
        self.suiteName = suiteName
        self.key = key
    }

    private var defaults: UserDefaults {
        suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    private var links: [String] {
        get { defaults.stringArray(forKey: key) ?? [] }
        nonmutating set {
            if newValue.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(newValue, forKey: key) }
        }
    }

    var isEmpty: Bool { links.isEmpty }

    /// Adds a link to the end. Sharing the same link again moves it there
    /// rather than queueing it twice.
    func add(_ url: URL) {
        var links = links.filter { $0 != url.absoluteString }
        links.append(url.absoluteString)
        self.links = Array(links.suffix(Self.limit))
    }

    /// The oldest link, removed from the inbox.
    func takeFirst() -> URL? {
        var links = links
        while !links.isEmpty {
            let first = links.removeFirst()
            self.links = links
            if let url = URL(string: first) { return url }
        }
        return nil
    }

    func removeAll() {
        links = []
    }

    /// The first web link in shared text, for apps that share a message
    /// with the link in it ("Check out this job: https://…").
    static func firstWebLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).lazy
            .compactMap(\.url)
            .first { $0.scheme == "https" || $0.scheme == "http" }
    }
}
