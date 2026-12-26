#if DEBUG
import Foundation
import SwiftUI

/// Sample data for SwiftUI previews: no network, no account, no disk.
extension AppDependencies {
    static func preview(signedIn: Bool = true, snapshot: ApplicationSnapshot = .sample) -> AppDependencies {
        let store = JobStore(repository: PreviewApplicationRepository(snapshot: snapshot))
        return AppDependencies(auth: AuthModel(client: PreviewAuthClient(signedIn: signedIn)),
                               store: store,
                               postingImporter: PreviewPostingImporter(),
                               addDraft: ApplicationDraftStore(storage: InMemoryDraftStorage()))
    }
}

extension View {
    /// The sample dependencies, with the store already loaded, for a screen's preview.
    func previewDependencies(_ dependencies: AppDependencies = .preview()) -> some View {
        self.dependencies(dependencies)
            .task { await dependencies.store.load() }
    }
}

extension ApplicationSnapshot {
    /// Five live applications at different stages, then 26 older ones that
    /// finished, so the timeline insights have a history to work from.
    static let sample: ApplicationSnapshot = {
        let day: TimeInterval = 86_400
        let now = Date.now
        var apps: [ApplicationSummary] = []
        var events: [UUID: [TimelineEvent]] = [:]

        /// One application; `steps` are (kind, days after applying, round type).
        func add(_ role: String, _ company: String, _ status: ApplicationStatus, daysAgo: Double,
                 _ steps: [(EventKind, Double, RoundType?)] = [], salary: (Int, Int)? = nil,
                 mode: WorkMode? = nil, source: JobSource? = nil) {
            let id = UUID()
            let applied = now.addingTimeInterval(-daysAgo * day)
            let timeline = [TimelineEvent(id: UUID(), kind: .applied, occurredAt: applied, note: nil)]
                + steps.map { kind, after, round in
                    TimelineEvent(id: UUID(), kind: kind, occurredAt: applied.addingTimeInterval(after * day),
                                  note: nil, roundType: round)
                }
            let reply = InsightQueries.firstReply(in: timeline)?.occurredAt
            apps.append(ApplicationSummary(
                id: id, companyName: company, roleTitle: role, level: nil, source: source,
                status: status == .ghosted ? .applied : status, displayStatus: status,
                appliedAt: applied, firstResponseAt: reply,
                daysToResponse: reply.map { $0.timeIntervalSince(applied) / day },
                lastEventAt: timeline.map(\.occurredAt).filter { $0 <= now }.max(), location: "New York, NY",
                workMode: mode, salaryMin: salary?.0, salaryMax: salary?.1, salaryCurrency: "USD",
                salaryPeriod: .year, jobUrl: nil, notes: nil, createdAt: applied))
            events[id] = timeline
        }

        add("iOS Engineer", "Northwind", .interviewing, daysAgo: 12,
            [(.response, 4, nil), (.roundScheduled, 14, .technical)],
            salary: (150_000, 180_000), mode: .hybrid, source: .companySite)
        // A recruiter screen a few hours from now.
        add("Product Engineer", "Contoso", .screening, daysAgo: 6,
            [(.response, 4, nil), (.roundScheduled, 6.2, .recruiterScreen)],
            mode: .remote, source: .linkedin)
        add("Mobile Developer", "Fabrikam", .applied, daysAgo: 2, salary: (120_000, 140_000))
        add("Software Engineer", "Tailspin", .rejected, daysAgo: 20,
            [(.response, 4, nil), (.rejected, 7, nil)], source: .referral)
        add("Swift Developer", "Litware", .ghosted, daysAgo: 30, mode: .onsite)
        // Interviewed weeks ago and heard nothing since: shows as slow.
        add("Senior iOS Engineer", "Globex", .interviewing, daysAgo: 34,
            [(.response, 4, nil), (.roundScheduled, 9, .recruiterScreen), (.roundScheduled, 13, .technical)])

        let companies = ["Adventure Works", "Wingtip", "Woodgrove", "Proseware", "Lucerne", "Coho",
                         "Alpine Ski House", "Blue Yonder", "City Power", "Fourth Coffee", "Humongous",
                         "Lamna", "Relecloud", "Southridge", "Trey Research", "VanArsdel",
                         "Wide World", "A. Datum", "Bellows", "Munson's", "Graphic Institute",
                         "Consolidated", "Margie's", "Liberty", "Woodford"]
        for (i, company) in companies.enumerated() {
            let ago = 40 + Double(i) * 3
            let wait = 3 + Double(i % 6)
            switch i % 5 {
            case 0:
                add("iOS Engineer", company, .ghosted, daysAgo: ago, [(.followUp, 10, nil)])
            case 1:
                add("Software Engineer", company, .rejected, daysAgo: ago, [(.rejected, wait, nil)])
            case 2:
                add("Mobile Engineer", company, .rejected, daysAgo: ago,
                    [(.followUp, 2, nil), (.response, wait, nil), (.rejected, wait + 4, nil)])
            case 3:
                add("iOS Engineer", company, .rejected, daysAgo: ago,
                    [(.response, wait, nil), (.roundScheduled, wait + 4, .recruiterScreen),
                     (.roundScheduled, wait + 9, .technical), (.rejected, wait + 13, nil)])
            default:
                let offer = i % 10 == 4
                add("Senior iOS Engineer", company, offer ? .offer : .rejected, daysAgo: ago,
                    [(.response, wait, nil), (.roundScheduled, wait + 3, .recruiterScreen),
                     (.roundScheduled, wait + 9, .technical), (.roundScheduled, wait + 16, .onsite),
                     (offer ? .offerReceived : .rejected, wait + 21, nil)])
            }
        }

        return ApplicationSnapshot(
            applications: apps,
            stats: DashboardStats(totalApplied: apps.count, activePipeline: 4, responseRate: 0.6,
                                  positiveResponseRate: 0.4, medianDaysToResponse: 5, interviewRate: 0.35,
                                  offerRate: 0.1, ghosted: 6),
            funnel: [FunnelLink(source: "Applied", target: "Responded", value: 20),
                     FunnelLink(source: "Applied", target: "Ghosted", value: 6),
                     FunnelLink(source: "Applied", target: "Awaiting reply", value: 1),
                     FunnelLink(source: "Responded", target: "Interviewed", value: 12),
                     FunnelLink(source: "Responded", target: "Rejected", value: 8)],
            events: events,
            lastSyncedAt: now)
    }()
}

/// A repository that holds the sample in memory. Writes do nothing.
final class PreviewApplicationRepository: ApplicationRepository {
    private let snapshot: ApplicationSnapshot

    init(snapshot: ApplicationSnapshot) {
        self.snapshot = snapshot
    }

    func cached() throws -> ApplicationSnapshot { snapshot }
    /// Takes a moment, like a real sync, so the updating state can be seen.
    func sync() async throws -> ApplicationSnapshot {
        try await Task.sleep(for: .seconds(1.5))
        return snapshot
    }
    func logApplication(_ input: ApplicationInput) async throws {}
    func updateApplication(_ input: ApplicationInput) async throws {}
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {}
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {}
    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws {}
    func deleteEvent(_ eventID: UUID) async throws {}
    func deleteApplication(_ applicationID: UUID) async throws {}
    func clear() throws {}
}

/// Signed in (or out) from the start; every call succeeds. Signing out or
/// deleting the account goes to the sign-in screen, and nothing leaves the device.
final class PreviewAuthClient: AuthClient {
    private let signedIn: Bool
    private var continuation: AsyncStream<AuthModel.Session?>.Continuation?

    init(signedIn: Bool) {
        self.signedIn = signedIn
    }

    func sessionChanges() -> AsyncStream<AuthModel.Session?> {
        let session = signedIn ? AuthModel.Session(email: "preview@example.com") : nil
        return AsyncStream { continuation in
            self.continuation = continuation
            continuation.yield(session)
        }
    }

    func signIn(email: String, password: String) async throws {}
    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthModel.SignUpResult {
        .confirmationSent
    }
    func resendConfirmation(to email: String, redirectTo: URL) async throws {}
    func session(from url: URL) async throws {}
    func signOut() async throws { continuation?.yield(nil) }
    func deleteAccount() async throws { continuation?.yield(nil) }
}

/// Reads every link as the same sample posting, taking about as long as a
/// real read so the reading state can be seen.
nonisolated struct PreviewPostingImporter: JobPostingImporting {
    func details(for url: URL) async throws -> ImportedPosting {
        try await Task.sleep(for: .seconds(2.5))
        var details = PostingDetails()
        details.roleTitle = "iOS Engineer"
        details.companyName = "Northwind"
        details.location = "New York, NY"
        details.workMode = .hybrid
        return ImportedPosting(details: details, siteName: "Greenhouse")
    }
}
#endif
