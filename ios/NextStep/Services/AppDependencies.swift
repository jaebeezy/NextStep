import Foundation
import SwiftUI

/// Everything the app is built from, made once at launch: the composition
/// root. Screens get these from the environment and never pick concrete
/// classes themselves, so previews and tests can hand in their own.
struct AppDependencies {
    let auth: AuthModel
    let store: JobStore
    let postingImporter: any JobPostingImporting

    /// The real app: Supabase behind both ports, cached in SwiftData.
    static func live() -> AppDependencies {
        let repository = CachedApplicationRepository(remote: SupabaseApplicationRemote(client: supabase),
                                                     container: AppDataStore.shared)
        return AppDependencies(auth: AuthModel(client: SupabaseAuthClient(client: supabase)),
                               store: JobStore(repository: repository),
                               postingImporter: JobPostingImporter())
    }

    /// True inside the unit-test run. The tests are hosted by the app but bring
    /// their own fakes, so the app stays idle instead of signing in and syncing.
    static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

extension View {
    /// Puts every dependency in the environment for the screens below.
    func dependencies(_ dependencies: AppDependencies) -> some View {
        environment(dependencies.auth)
            .environment(dependencies.store)
            .environment(\.postingImporter, dependencies.postingImporter)
    }
}

extension EnvironmentValues {
    /// Reads job posting links for the add and edit forms.
    @Entry var postingImporter: any JobPostingImporting = JobPostingImporter()
}
