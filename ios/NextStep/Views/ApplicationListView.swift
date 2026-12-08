import SwiftUI

struct ApplicationListView: View {
    @Environment(JobStore.self) private var store

    @State private var sortKey: SortKey = .applied
    @State private var ascending = false
    @State private var statusFilter: ApplicationStatus?
    @State private var search = ""

    private var rows: [ApplicationSummary] {
        ApplicationQueries.rows(store.applications, status: statusFilter, search: search,
                                sortKey: sortKey, ascending: ascending)
    }

    var body: some View {
        NavigationStack {
            List(rows) { app in
                NavigationLink(value: app.id) {
                    ApplicationRow(application: app)
                }
            }
            .navigationTitle("Applications")
            .navigationDestination(for: UUID.self) { id in
                ApplicationDetailView(applicationID: id)
            }
            .searchable(text: $search, prompt: "Company or job title")
            .refreshable { await store.refresh(force: true) }
            .overlay { emptyState }
            .accountButton()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { sortMenu }
            }
            .onChange(of: sortKey) { _, key in ascending = key.defaultAscending }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView()
        } else if store.applications.isEmpty {
            ContentUnavailableView("No Applications Yet", systemImage: "tray",
                                   description: Text("Add one from the Add tab."))
        } else if rows.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: $sortKey) {
                ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Order", selection: $ascending) {
                Label("Ascending", systemImage: "arrow.up").tag(true)
                Label("Descending", systemImage: "arrow.down").tag(false)
            }
            Section("Show") {
                Picker("Status", selection: $statusFilter) {
                    Text("All Statuses").tag(ApplicationStatus?.none)
                    ForEach(ApplicationStatus.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
        } label: {
            Label("Sort and Filter", systemImage: statusFilter == nil
                  ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
    }
}

struct ApplicationRow: View {
    let application: ApplicationSummary
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility text sizes there's no room beside the title,
        // so the badge and date move under it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(application.roleTitle)
                    .font(.headline)
                Text(application.companyName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let salary = application.salaryText {
                    Text(salary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 6) {
                StatusBadge(status: application.displayStatus)
                if let applied = application.appliedAt {
                    Text(applied, format: .dateTime.month(.abbreviated).day())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
