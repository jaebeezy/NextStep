import Foundation
import WebKit

/// A web page as a person sees it once it has loaded: its title, its visible
/// text, and any schema.org JSON-LD it publishes for search engines.
nonisolated struct PageText: Equatable, Sendable {
    var title: String
    var text: String
    /// The bodies of the page's `application/ld+json` scripts.
    var structuredData: [String] = []
    /// Where the link ended up after redirects.
    var finalURL: URL
}

/// Loads a link and reads its text. Swapped out in tests.
nonisolated protocol PageReading: Sendable {
    func read(_ url: URL) async throws -> PageText
}

/// Reads a page in an off-screen web view, so pages that build themselves
/// with JavaScript (Workday, Ashby and most careers sites) are read after
/// they've filled in, as a person would see them. Nothing is kept: no
/// cookies, no cache.
nonisolated struct WebPageReader: PageReading {
    /// The longest a page gets to load and settle.
    var timeout: Duration = .seconds(15)

    func read(_ url: URL) async throws -> PageText {
        try await WebPageLoad().read(url, timeout: timeout)
    }
}

/// One page load. WebKit lives on the main actor.
@MainActor
private final class WebPageLoad: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private var loaded: CheckedContinuation<Void, any Error>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // A phone-sized page, so sites send the layout they'd show on an iPhone.
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        // Some sites turn away browsers they don't recognise.
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"
        super.init()
        webView.navigationDelegate = self
    }

    func read(_ url: URL, timeout: Duration) async throws -> PageText {
        let deadline = ContinuousClock.now + timeout
        defer { webView.stopLoading() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.load(url) }
            group.addTask {
                try await Task.sleep(until: deadline)
                throw JobPostingImportError.unreachable
            }
            try await group.next()
            group.cancelAll()
        }

        // JavaScript pages keep filling in after they "finish" loading: wait
        // until the text stops growing, or the time is up.
        var page = try await snapshot()
        var steady = 0
        while steady < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(400))
            let next = try await snapshot()
            steady = next.text.count == page.text.count && next.text.count > 200 ? steady + 1 : 0
            page = next
        }
        return page
    }

    private func load(_ url: URL) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                loaded = continuation
                webView.load(URLRequest(url: url))
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    private func finish(_ result: Result<Void, any Error>) {
        loaded?.resume(with: result)
        loaded = nil
    }

    /// The page's title, visible text and JSON-LD, read in one script.
    private func snapshot() async throws -> PageText {
        let script = """
        JSON.stringify({
          title: document.title || "",
          text: document.body ? document.body.innerText : "",
          ld: Array.from(document.querySelectorAll('script[type="application/ld+json"]')).map(s => s.textContent)
        })
        """
        struct Snapshot: Decodable { let title: String; let text: String; let ld: [String] }
        guard let json = try await webView.evaluateJavaScript(script) as? String,
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)) else {
            throw JobPostingImportError.unreachable
        }
        return PageText(title: snapshot.title, text: snapshot.text, structuredData: snapshot.ld,
                        finalURL: webView.url ?? URL(string: "about:blank")!)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(JobPostingImportError.unreachable))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: any Error) {
        finish(.failure(JobPostingImportError.unreachable))
    }

    /// A missing or broken page (404, 500) counts as unreachable.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async
        -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame, let http = navigationResponse.response as? HTTPURLResponse,
           !(200..<400).contains(http.statusCode) {
            finish(.failure(JobPostingImportError.unreachable))
            return .cancel
        }
        return .allow
    }
}
