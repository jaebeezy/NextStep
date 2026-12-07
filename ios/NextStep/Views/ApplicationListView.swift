import SwiftUI

struct ApplicationListView: View {
    @Environment(JobStore.self) private var store
    @Environment(AuthModel.self) private var auth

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
            .refreshable { await store.refresh() }
            .overlay { emptyState }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { accountMenu }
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

    private var accountMenu: some View {
        Menu {
            if case let .signedIn(email?) = auth.state {
                Text(email)
            }
            Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                Task {
                    try? await auth.signOut()
                    store.reset()
                }
            }
        } label: {
            Label("Account", systemImage: "person.crop.circle")
        }
    }
}

struct ApplicationRow: View {
    let application: ApplicationSummary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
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
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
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
