import SwiftUI

/// One application: its details, its timeline, and a menu to log what
/// happened next. The database derives the new status from each event.
struct ApplicationDetailView: View {
    @Environment(JobStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let applicationID: UUID
    /// Frosted: no background of its own and see-through rows, for a sheet
    /// whose material shows the screen behind it.
    var isFrosted = false
    /// Springs a little past full size as it opens, then settles.
    var bouncesIn = false

    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var eventSheet: EventSheetRequest?
    @State private var editing: ApplicationSummary?
    /// Bumped once when the screen appears, to play the bounce.
    @State private var opened = 0

    private var application: ApplicationSummary? {
        store.applications.first { $0.id == applicationID }
    }

    /// From the on-device cache; updates by itself after every sync.
    private var events: [TimelineEvent] { store.events(for: applicationID) }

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
        .inlineNavigationTitle()
        .sheet(item: $eventSheet) { request in
            EventSheet(request: request,
                       range: ApplicationRules.eventDateRange(for: request.kind,
                                                              appliedAt: application?.appliedAt)) { type, date in
                save(request, type: type, date: date)
            }
            .presentationDetents([.medium])
            .macSheetSize(width: 420, height: 380)
        }
        .sheet(item: $editing) { app in
            EditApplicationView(application: app, latestAppliedDate: latestAppliedDate)
                .macSheetSize(width: 520, height: 640)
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
            Group { sections(app) }
                .listRowBackground(isFrosted ? Color.secondaryGroupedBackground.opacity(0.5) : nil)
        }
        .scrollContentBackground(isFrosted ? .hidden : .automatic)
        #if os(iOS)
        // The NavigationStack draws its own opaque background too.
        .containerBackground(isFrosted ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Color.groupedBackground),
                             for: .navigation)
        #endif
        .keyframeAnimator(initialValue: bouncesIn && !reduceMotion ? 0.94 : 1.0, trigger: opened) { list, scale in
            list.scaleEffect(scale, anchor: .top)
        } keyframes: { _ in
            // Up past full size, a small dip back, then rest: a soft bounce.
            KeyframeTrack {
                SpringKeyframe(1.025, duration: 0.28, spring: .snappy)
                SpringKeyframe(0.995, duration: 0.18, spring: .smooth)
                SpringKeyframe(1.0, duration: 0.2, spring: .smooth)
            }
        }
        .onAppear { if bouncesIn && !reduceMotion && opened == 0 { opened += 1 } }
        .toolbar { toolbar(app) }
    }

    @ViewBuilder
    private func sections(_ app: ApplicationSummary) -> some View {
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
            if let wait = slowWait(app) {
                LabeledContent("Waiting", value: "\(wait.days) days (usually \(wait.usualDays))")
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

        Section {
            ForEach(events.reversed()) { event in
                timelineRow(event, app: app)
            }
        } header: {
            Text("Timeline")
        } footer: {
            if let closing = ApplicationRules.closingStep(of: events) {
                Text(Self.closedFooter(for: closing.kind))
            } else if events.count > 1 {
                Text("\(contextMenuGesture) a step to edit or delete it.")
            }
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ app: ApplicationSummary) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Edit") { editing = app }
                .disabled(isWorking)
        }
        ToolbarItem(placement: .primaryAction) {
            if isWorking {
                ProgressView()
            } else if !ApplicationRules.isClosed(events) {
                updateMenu(app)
            }
        }
    }

    /// Why nothing more can be logged, and how to undo it.
    static func closedFooter(for kind: EventKind) -> String {
        let reason = switch kind {
        case .withdrawn: "Withdrawing"
        case .offerAccepted: "Accepting an offer"
        default: "A rejection"
        }
        return "\(reason) ends the timeline. To log more, delete the \(kind.title) step."
    }

    /// Set when this application has waited clearly longer than usual for
    /// its next step, judged against the user's other applications.
    private func slowWait(_ app: ApplicationSummary) -> SlowApplication? {
        let timings = InsightQueries.stageTimings(store.applications, timelines: store.allTimelines)
        return InsightQueries.slowWait(for: app, timeline: events, timings: timings)
    }

    /// Offers only the steps that can come next (see `ApplicationRules.canLog`).
    private func updateMenu(_ app: ApplicationSummary) -> some View {
        Menu {
            Section("From them") {
                logButton(.response, app: app)
                logButton(.roundScheduled, app: app)
                logButton(.offerReceived, app: app)
                logButton(.rejected, app: app)
            }
            Section("From you") {
                logButton(.followUp, app: app)
                logButton(.offerAccepted, app: app)
                logButton(.offerDeclined, app: app)
                logButton(.withdrawn, app: app)
            }
        } label: {
            Label("Log Update", systemImage: "plus")
        }
    }

    /// Opens a sheet to date the step, today unless changed, so older
    /// applications can be logged after the fact.
    @ViewBuilder
    private func logButton(_ kind: EventKind, app: ApplicationSummary) -> some View {
        if ApplicationRules.canLog(kind, on: events, status: app.status) {
            Button(kind.title, systemImage: kind.systemImage) {
                eventSheet = EventSheetRequest(kind: kind, event: nil)
            }
        }
    }

    /// A plain row: touch and hold for Edit and Delete, or swipe to delete.
    /// The applied date is part of the application, so that row's Edit opens
    /// the application's Edit screen.
    private func timelineRow(_ event: TimelineEvent, app: ApplicationSummary) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(event.kind.title)
                Text(caption(for: event))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: event.kind.systemImage)
                .foregroundStyle(event.kind == .rejected ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
        }
        .disabled(isWorking)
        .contextMenu {
            Button("Edit", systemImage: "pencil") {
                if event.kind == .applied {
                    editing = app
                } else {
                    eventSheet = EventSheetRequest(kind: event.kind, event: event)
                }
            }
            if ApplicationRules.canDelete(event.kind) {
                Button("Delete", systemImage: "trash", role: .destructive) { delete(event) }
            }
        }
        .swipeActions {
            if ApplicationRules.canDelete(event.kind) {
                Button("Delete", systemImage: "trash", role: .destructive) { delete(event) }
            }
        }
    }

    /// The date, with an interview's type and time: "Technical · Dec 15, 2026 at 3:00 PM".
    private func caption(for event: TimelineEvent) -> String {
        guard event.kind == .roundScheduled else {
            return event.occurredAt.formatted(date: .abbreviated, time: .omitted)
        }
        let when = event.occurredAt.formatted(date: .abbreviated, time: .shortened)
        return event.roundType.map { "\($0.title) · \(when)" } ?? when
    }

    private func save(_ request: EventSheetRequest, type: RoundType, date: Date) {
        perform {
            if let event = request.event {
                try await store.updateEvent(event.id, at: date,
                                            roundType: event.kind == .roundScheduled ? type : nil)
            } else if request.kind == .roundScheduled {
                try await store.scheduleRound(type, at: date, for: applicationID)
            } else {
                try await store.logEvent(request.kind, for: applicationID, at: date)
            }
        }
    }

    private func delete(_ event: TimelineEvent) {
        perform { try await store.deleteEvent(event.id) }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await action()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Which timeline step a sheet is for: a new one of `kind`, or `event` to re-date.
struct EventSheetRequest: Identifiable {
    let id = UUID()
    let kind: EventKind
    let event: TimelineEvent?
}

/// Dates a timeline step: a new one (today unless changed) or an existing one.
/// An interview also gets its type and a time.
private struct EventSheet: View {
    @Environment(\.dismiss) private var dismiss
    let request: EventSheetRequest
    let range: ClosedRange<Date>
    var onSave: (RoundType, Date) -> Void

    @State private var type: RoundType
    @State private var date: Date

    init(request: EventSheetRequest, range: ClosedRange<Date>, onSave: @escaping (RoundType, Date) -> Void) {
        self.request = request
        self.range = range
        self.onSave = onSave
        _date = State(initialValue: (request.event?.occurredAt ?? .now).clamped(to: range))
        _type = State(initialValue: request.event?.roundType ?? .recruiterScreen)
    }

    private var isInterview: Bool { request.kind == .roundScheduled }

    var body: some View {
        NavigationStack {
            Form {
                if isInterview {
                    Picker("Type", selection: $type) {
                        ForEach(RoundType.allCases) { Text($0.title).tag($0) }
                    }
                }
                CustomClosableDatePicker(title: isInterview ? "When" : "Date", selection: $date,
                                         range: range, includesTime: isInterview)
            }
            .navigationTitle(request.kind.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        onSave(type, date.clamped(to: range))
                        dismiss()
                    }
                }
            }
        }
    }
}

/// An application opened from the Applications list on iPhone and iPad: a
/// glass sheet that zooms out of its card, with the list blurred behind it.
/// Swiping down shrinks it back into the card.
struct ApplicationDetailSheet: View {
    let applicationID: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ApplicationDetailView(applicationID: applicationID, isFrosted: true, bouncesIn: true)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        // Just short of full height: a full-height sheet hides the screen
        // behind it, while a shorter one floats as glass with the list showing
        // through.
        .presentationDetents([.fraction(0.94)])
    }
}

extension Date {
    func clamped(to range: ClosedRange<Date>) -> Date {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

#Preview {
    NavigationStack {
        ApplicationDetailView(applicationID: ApplicationSnapshot.sample.applications[0].id)
    }
    .previewDependencies()
}
