#if DEBUG
import Foundation
import SwiftUI

/// Sample data for SwiftUI previews: no network, no account, no disk.
extension AppDependencies {
    static func preview(signedIn: Bool = true, snapshot: ApplicationSnapshot = .sample) -> AppDependencies {
        let store = JobStore(repository: PreviewApplicationRepository(snapshot: snapshot))
        return AppDependencies(auth: AuthModel(client: PreviewAuthClient(signedIn: signedIn)),
                               store: store,
                               postingImporter: PreviewPostingImporter())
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
    /// Five applications at different stages, with timelines and stats.
    static let sample: ApplicationSnapshot = {
        let day: TimeInterval = 86_400
        let now = Date.now
        func app(_ role: String, _ company: String, _ status: ApplicationStatus, daysAgo: Double,
                 salary: (Int, Int)? = nil, mode: WorkMode? = nil, source: JobSource? = nil) -> ApplicationSummary {
            let applied = now.addingTimeInterval(-daysAgo * day)
            let responded = status == .applied || status == .ghosted ? nil : applied.addingTimeInterval(4 * day)
            return ApplicationSummary(
                id: UUID(), companyName: company, roleTitle: role, level: nil, source: source,
                status: status == .ghosted ? .applied : status, displayStatus: status,
                appliedAt: applied, firstResponseAt: responded, daysToResponse: responded.map { _ in 4 },
                lastEventAt: responded ?? applied, location: "New York, NY", workMode: mode,
                salaryMin: salary?.0, salaryMax: salary?.1, salaryCurrency: "USD", salaryPeriod: .year,
                jobUrl: nil, notes: nil, createdAt: applied)
        }
        let apps = [
            app("iOS Engineer", "Northwind", .interviewing, daysAgo: 12, salary: (150_000, 180_000),
                mode: .hybrid, source: .companySite),
            app("Product Engineer", "Contoso", .screening, daysAgo: 6, mode: .remote, source: .linkedin),
            app("Mobile Developer", "Fabrikam", .applied, daysAgo: 2, salary: (120_000, 140_000)),
            app("Software Engineer", "Tailspin", .rejected, daysAgo: 20, source: .referral),
            app("Swift Developer", "Litware", .ghosted, daysAgo: 30, mode: .onsite),
        ]
        var events: [UUID: [TimelineEvent]] = [:]
        for app in apps {
            var timeline = [TimelineEvent(id: UUID(), kind: .applied, occurredAt: app.appliedAt ?? now, note: nil)]
            if let responded = app.firstResponseAt {
                timeline.append(TimelineEvent(id: UUID(), kind: .response, occurredAt: responded, note: nil))
            }
            if app.status == .interviewing {
                timeline.append(TimelineEvent(id: UUID(), kind: .roundScheduled, occurredAt: now.addingTimeInterval(2 * day),
                                              note: nil, roundType: .technical))
            }
            if app.status == .rejected {
                timeline.append(TimelineEvent(id: UUID(), kind: .rejected,
                                              occurredAt: (app.firstResponseAt ?? now).addingTimeInterval(3 * day), note: nil))
            }
            events[app.id] = timeline
        }
        return ApplicationSnapshot(
            applications: apps,
            stats: DashboardStats(totalApplied: 5, activePipeline: 3, responseRate: 0.6, positiveResponseRate: 0.4,
                                  medianDaysToResponse: 4, interviewRate: 0.2, offerRate: 0, ghosted: 1),
            funnel: [FunnelLink(source: "Applied", target: "Responded", value: 3),
                     FunnelLink(source: "Applied", target: "Ghosted", value: 1),
                     FunnelLink(source: "Applied", target: "Awaiting reply", value: 1),
                     FunnelLink(source: "Responded", target: "Interviewed", value: 1),
                     FunnelLink(source: "Responded", target: "Rejected", value: 1)],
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
    func sync() async throws -> ApplicationSnapshot { snapshot }
    func logApplication(_ input: ApplicationInput) async throws {}
    func updateApplication(_ input: ApplicationInput) async throws {}
    func logEvent(_ kind: EventKind, for applicationID: UUID, at date: Date) async throws {}
    func scheduleRound(_ type: RoundType, at date: Date, for applicationID: UUID) async throws {}
    func updateEvent(_ eventID: UUID, at date: Date, roundType: RoundType?) async throws {}
    func deleteEvent(_ eventID: UUID) async throws {}
    func deleteApplication(_ applicationID: UUID) async throws {}
    func clear() throws {}
}

/// Signed in (or out) from the start; every call succeeds.
final class PreviewAuthClient: AuthClient {
    private let signedIn: Bool

    init(signedIn: Bool) {
        self.signedIn = signedIn
    }

    func sessionChanges() -> AsyncStream<AuthModel.Session?> {
        let session = signedIn ? AuthModel.Session(email: "preview@example.com") : nil
        return AsyncStream { continuation in
            continuation.yield(session)
        }
    }

    func signIn(email: String, password: String) async throws {}
    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthModel.SignUpResult {
        .confirmationSent
    }
    func resendConfirmation(to email: String, redirectTo: URL) async throws {}
    func session(from url: URL) async throws {}
    func signOut() async throws {}
}

/// Reads every link as the same sample posting.
nonisolated struct PreviewPostingImporter: JobPostingImporting {
    func details(for url: URL) async throws -> ImportedPosting {
        var details = PostingDetails()
        details.roleTitle = "iOS Engineer"
        details.companyName = "Northwind"
        details.location = "New York, NY"
        details.workMode = .hybrid
        return ImportedPosting(details: details, siteName: "Greenhouse")
    }
}
#endif
