import EventKit
import EventKitUI
import SwiftUI

/// Interviews coming up, and past ones, on a month calendar or as a list.
struct UpcomingView: View {
    enum Mode: String {
        case calendar, list
    }

    @Environment(JobStore.self) private var store
    @AppStorage("upcomingMode") private var mode: Mode = .calendar
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    /// The interview waiting in the Add to Calendar sheet.
    @State private var addingToCalendar: UpcomingInterview?

    private var agenda: Agenda {
        UpcomingQueries.agenda(store.applications, timelines: store.allTimelines)
    }

    var body: some View {
        NavigationStack {
            let agenda = agenda
            List {
                switch mode {
                case .calendar: calendarSections(agenda)
                case .list: listSections(agenda)
                }
            }
            .navigationTitle("Upcoming")
            .navigationDestination(for: UUID.self) { id in
                ApplicationDetailView(applicationID: id)
            }
            .refreshable { await store.refresh(force: true) }
            .overlay { emptyState(agenda) }
            .accountButton()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // In the toolbar, so it stays in reach however far the list scrolls.
                    Button(mode == .calendar ? "Show as List" : "Show as Calendar",
                           systemImage: mode == .calendar ? "list.bullet" : "calendar") {
                        withAnimation { mode = mode == .calendar ? .list : .calendar }
                    }
                }
            }
            .sheet(item: $addingToCalendar) { interview in
                CalendarEventSheet(interview: interview)
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: Calendar

    @ViewBuilder
    private func calendarSections(_ agenda: Agenda) -> some View {
        Section {
            AgendaCalendar(markers: agenda.markers(), selectedDay: $selectedDay)
        } footer: {
            MarkerLegend()
        }

        let interviews = agenda.interviews(on: selectedDay)
        Section(dayTitle(selectedDay)) {
            ForEach(interviews) { interview in
                interviewLink(interview, showsDate: false)
            }
            if interviews.isEmpty {
                Text("Nothing on this day")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    // MARK: List

    @ViewBuilder
    private func listSections(_ agenda: Agenda) -> some View {
        let interviews = Dictionary(grouping: agenda.upcomingInterviews()) { UpcomingQueries.group(of: $0.date) }
        ForEach(UpcomingInterview.Group.allCases, id: \.self) { group in
            if let items = interviews[group] {
                Section(group.title) {
                    ForEach(items) { interviewLink($0, showsDate: group >= .thisWeek) }
                }
            }
        }
    }

    // MARK: Rows

    private func interviewLink(_ interview: UpcomingInterview, showsDate: Bool) -> some View {
        NavigationLink(value: interview.application.id) {
            InterviewRow(interview: interview, showsDate: showsDate)
        }
        .swipeActions(edge: .leading) {
            if interview.date > .now {
                Button("Add to Calendar", systemImage: "calendar.badge.plus") { addingToCalendar = interview }
                    .tint(.blue)
            }
        }
        .contextMenu {
            if interview.date > .now {
                Button("Add to Calendar", systemImage: "calendar.badge.plus") { addingToCalendar = interview }
            }
        }
    }

    @ViewBuilder
    private func emptyState(_ agenda: Agenda) -> some View {
        if !store.hasLoaded {
            ProgressView()
        } else if mode == .list && agenda.upcomingInterviews().isEmpty {
            ContentUnavailableView(
                "Nothing Coming Up", systemImage: "calendar",
                description: Text("Interviews you schedule show up here."))
        }
    }
}

/// An interview: what kind, for which job, and when.
struct InterviewRow: View {
    let interview: UpcomingInterview
    /// For interviews past tomorrow, the date goes with the time.
    let showsDate: Bool

    var body: some View {
        let past = interview.date < .now
        HStack(alignment: .firstTextBaseline) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(interview.title)
                        .font(.headline)
                    Text("\(interview.application.roleTitle) · \(interview.application.companyName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "calendar")
                    .foregroundStyle(past ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if showsDate {
                    Text(interview.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                }
                Text(interview.date.formatted(date: .omitted, time: .shortened))
                    .foregroundStyle(showsDate || past ? .secondary : .primary)
            }
            .font(.subheadline)
            .monospacedDigit()
            .fixedSize()
        }
    }
}

/// What the dots under the calendar's dates mean, so color isn't the only cue.
private struct MarkerLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            item("Interview", color: .accentColor)
            item("Past interview", color: Color(.systemGray3))
        }
        .font(.caption)
    }

    private func item(_ title: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Circle().fill(color).frame(width: 7, height: 7)
        }
        .labelStyle(.titleAndIcon)
    }
}

// MARK: The month calendar

/// Apple's month calendar (`UICalendarView`), with dots under days that
/// hold interviews or follow-ups, and the selected day bound to `selectedDay`.
private struct AgendaCalendar: UIViewRepresentable {
    let markers: [DateComponents: DayMarkers]
    @Binding var selectedDay: Date

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = .current
        view.fontDesign = .rounded
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        selection.selectedDate = view.calendar.dateComponents([.year, .month, .day], from: selectedDay)
        view.selectionBehavior = selection
        context.coordinator.markers = markers
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        // Redraw only the days whose dots changed.
        let changed = Set(markers.keys).union(coordinator.markers.keys)
            .filter { markers[$0] != coordinator.markers[$0] }
        coordinator.markers = markers
        if !changed.isEmpty {
            view.reloadDecorations(forDateComponents: changed.map { day in
                var components = day
                components.calendar = view.calendar
                return components
            }, animated: true)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        let size = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: size.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: AgendaCalendar
        var markers: [DateComponents: DayMarkers] = [:]

        init(parent: AgendaCalendar) {
            self.parent = parent
        }

        func calendarView(_ calendarView: UICalendarView,
                          decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            guard let marker = markers[Agenda.day(dateComponents)] else { return nil }
            var colors: [UIColor] = []
            if marker.upcomingInterview { colors.append(UIColor(Color.accentColor)) }
            if marker.pastInterview { colors.append(.systemGray3) }
            guard !colors.isEmpty else { return nil }
            return .customView { DotsView(colors: colors) }
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard let dateComponents, let date = Calendar.current.date(from: dateComponents) else { return }
            parent.selectedDay = Calendar.current.startOfDay(for: date)
        }
    }
}

/// A row of small dots, sized by how many there are. Frame-based, since
/// the calendar sizes its decorations from their intrinsic size.
private final class DotsView: UIView {
    private static let diameter: CGFloat = 6
    private static let spacing: CGFloat = 3
    private let colors: [UIColor]

    init(colors: [UIColor]) {
        self.colors = colors
        super.init(frame: CGRect(origin: .zero, size: Self.size(for: colors.count)))
        isOpaque = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func size(for count: Int) -> CGSize {
        CGSize(width: CGFloat(count) * diameter + CGFloat(max(count - 1, 0)) * spacing, height: diameter)
    }

    override var intrinsicContentSize: CGSize { Self.size(for: colors.count) }

    override func draw(_ rect: CGRect) {
        let origin = CGPoint(x: (bounds.width - intrinsicContentSize.width) / 2,
                             y: (bounds.height - Self.diameter) / 2)
        for (index, color) in colors.enumerated() {
            color.resolvedColor(with: traitCollection).setFill()
            let x = origin.x + CGFloat(index) * (Self.diameter + Self.spacing)
            UIBezierPath(ovalIn: CGRect(x: x, y: origin.y, width: Self.diameter, height: Self.diameter)).fill()
        }
    }
}

// MARK: Add to Calendar

/// The system's new-event sheet, filled in for an interview. Since iOS 17 it
/// runs outside the app, so it needs no calendar permission: the user saves
/// or cancels it there.
private struct CalendarEventSheet: UIViewControllerRepresentable {
    let interview: UpcomingInterview
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = "\(interview.title): \(interview.application.companyName)"
        event.startDate = interview.date
        event.endDate = interview.date.addingTimeInterval(3_600)
        event.notes = interview.application.roleTitle
        event.url = interview.application.jobUrl.flatMap(URL.init(string:))
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func eventEditViewController(_ controller: EKEventEditViewController,
                                     didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}

#Preview {
    UpcomingView().dependencies(.preview())
}
