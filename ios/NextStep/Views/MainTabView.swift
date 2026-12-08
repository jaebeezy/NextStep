import SwiftUI

enum AppTab: Hashable {
    case add, applications, insights
}

/// The signed-in app: a standard tab bar, which iOS 26 draws in Liquid Glass.
struct MainTabView: View {
    @State private var store = JobStore(repository: CachedApplicationRepository(
        remote: SupabaseApplicationRemote(), container: AppDataStore.shared))
    @State private var tab: AppTab = .add
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var store = store
        TabView(selection: $tab) {
            Tab("Add", systemImage: "plus.circle", value: AppTab.add) {
                AddApplicationView { tab = .applications }
            }
            Tab("Applications", systemImage: "list.bullet.rectangle", value: AppTab.applications) {
                ApplicationListView()
            }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: AppTab.insights) {
                InsightsView()
            }
        }
        .environment(store)
        // Cached data first, then a sync; again whenever the app comes back.
        .task { await store.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refresh() } }
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { store.errorMessage != nil },
                                    set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

/// A colored capsule naming an application's status.
struct StatusBadge: View {
    let status: ApplicationStatus

    var body: some View {
        Text(status.title)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(status.color)
            .background(status.color.opacity(0.15), in: .capsule)
    }
}
