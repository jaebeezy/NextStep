import SwiftUI

/// One application: its details, its timeline, and a menu to log what
/// happened next. The database derives the new status from each event.
struct ApplicationDetailView: View {
    @Environment(JobStore.self) private var store
    let applicationID: UUID

    @State private var events: [TimelineEvent] = []
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showingInterviewSheet = false
    @State private var editing: ApplicationSummary?

    private var application: ApplicationSummary? {
        store.applications.first { $0.id == applicationID }
    }

    /// The applied date can't move past the first later step on the timeline.
    private var latestAppliedDate: Date {
        let firstOther = events.filter { $0.kind != .applied }.map(\.occurredAt).min()
        return min(firstOther ?? .now, .now)
    }

    var body: some View {
        Group {
            if let app = application {
                content(app)
            } else {
                ContentUnavailableView("Application Not Found", systemImage: "questionmark.folder")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadEvents() }
        .sheet(isPresented: $showingInterviewSheet) {
            InterviewSheet { type, date in
                perform { try await store.scheduleRound(type, at: date, for: applicationID) }
            }
            .presentationDetents([.medium])
        }
        // An edit can move the "Applied" event, so reload the timeline afterwards.
        .sheet(item: $editing, onDismiss: { Task { await loadEvents() } }) { app in
            EditApplicationView(application: app, latestAppliedDate: latestAppliedDate)
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil },
                                                       set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func content(_ app: ApplicationSummary) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.roleTitle).font(.title2.bold())
                    Text(app.companyName).font(.title3).foregroundStyle(.secondary)
                    StatusBadge(status: app.displayStatus).padding(.top, 4)
                }
                .padding(.vertical, 4)
            }

            Section("Details") {
                if let applied = app.appliedAt {
                    LabeledContent("Applied", value: applied.formatted(date: .abbreviated, time: .omitted))
                }
                if let days = app.daysToResponse {
                    LabeledContent("First reply after", value: "\(Int(days.rounded())) days")
                }
                if let salary = app.salaryText { LabeledContent("Salary", value: salary) }
                if let level = app.level { LabeledContent("Level", value: level) }
                if let location = app.location { LabeledContent("Location", value: location) }
                if let mode = app.workMode { LabeledContent("Work mode", value: mode.title) }
                if let source = app.source { LabeledContent("Found via", value: source.title) }
                if let link = app.jobUrl, let url = URL(string: link) {
                    Link(destination: url) {
                        Label("Open Job Posting", systemImage: "safari")
                    }
                }
            }

            if let notes = app.notes {
                Section("Notes") { Text(notes) }
            }

            Section("Timeline") {
                ForEach(events.reversed()) { event in
                    Label {
                        VStack(alignment: .leading) {
                            Text(event.kind.title)
                            Text(event.occurredAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: event.kind.systemImage)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { editing = app }
                    .disabled(isWorking)
            }
            ToolbarItem(placement: .primaryAction) {
                if isWorking {
                    ProgressView()
                } else {
                    updateMenu(app)
                }
            }
        }
    }

    private func updateMenu(_ app: ApplicationSummary) -> some View {
        Menu {
            Section("From them") {
                logButton(.response)
                Button(EventKind.roundScheduled.title, systemImage: EventKind.roundScheduled.systemImage) {
                    showingInterviewSheet = true
                }
                logButton(.offerReceived)
                logButton(.rejected)
            }
            Section("From you") {
                logButton(.followUp)
                if app.status == .offer {
                    logButton(.offerAccepted)
                    logButton(.offerDeclined)
                }
                logButton(.withdrawn)
            }
        } label: {
            Label("Log Update", systemImage: "plus")
        }
    }

    private func logButton(_ kind: EventKind) -> some View {
        Button(kind.title, systemImage: kind.systemImage) {
            perform { try await store.logEvent(kind, for: applicationID) }
        }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await action()
                await loadEvents()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadEvents() async {
        do {
            events = try await store.events(for: applicationID)
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct InterviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (RoundType, Date) -> Void

    @State private var type: RoundType = .recruiterScreen
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(RoundType.allCases) { Text($0.title).tag($0) }
                }
                DatePicker("When", selection: $date)
            }
            .navigationTitle("Interview Scheduled")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        onSave(type, date)
                        dismiss()
                    }
                }
            }
        }
    }
}
