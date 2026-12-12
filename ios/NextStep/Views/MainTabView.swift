import SwiftUI

/// String raw values let scene storage remember the tab across launches.
enum AppTab: String, Hashable {
    case applications, upcoming, insights
}

/// The signed-in app: a standard tab bar, which iOS 26 draws in Liquid Glass.
struct MainTabView: View {
    @Environment(JobStore.self) private var store
    @SceneStorage("tab") private var tab: AppTab = .applications
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $tab) {
            Tab("Applications", systemImage: "list.bullet.rectangle", value: AppTab.applications) {
                ApplicationListView()
            }
            Tab("Upcoming", systemImage: "calendar", value: AppTab.upcoming) {
                UpcomingView()
            }
            .badge(UpcomingQueries.agenda(store.applications, timelines: store.allTimelines).badgeCount())
            Tab("Insights", systemImage: "chart.bar.xaxis", value: AppTab.insights) {
                InsightsView()
            }
        }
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

#Preview {
    MainTabView().dependencies(.preview())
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
