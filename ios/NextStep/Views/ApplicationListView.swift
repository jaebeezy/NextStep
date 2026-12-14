import SwiftUI

struct ApplicationListView: View {
    @Environment(JobStore.self) private var store
    @Environment(ApplicationDraftStore.self) private var drafts
    @Environment(\.scenePhase) private var scenePhase

    @State private var sortKey: SortKey = .applied
    @State private var ascending = false
    @State private var statusFilter: ApplicationStatus?
    @State private var search = ""
    /// The application waiting on the Delete confirmation.
    @State private var deleting: ApplicationSummary?
    @State private var deleteError: String?
    /// Scene storage, so if iOS ends the app with the New Application sheet
    /// open, it opens again at relaunch (with its draft, which is kept apart).
    @SceneStorage("addingApplication") private var isAdding = false
    /// A link shared from another app while the draft held something else,
    /// waiting on the user to replace the draft or not.
    @State private var sharedLink: URL?
    #if os(macOS)
    /// The clicked row, which opens its application (see `applicationList`).
    @State private var openedID: UUID?
    #endif
    /// Each row's card is where its application zooms open from, and back to.
    @Namespace private var zoom
    /// The application open in its sheet (iPhone and iPad).
    @State private var opened: OpenedApplication?
    /// How far the list has scrolled from the top, for the header behind it.
    @State private var scrollOffset: CGFloat = 0
    /// Where the list shows rows on screen, inside its bars, in global coordinates.
    @State private var visibleRows: CGRect = .zero

    private var rows: [ApplicationSummary] {
        ApplicationQueries.rows(store.applications, status: statusFilter, search: search,
                                sortKey: sortKey, ascending: ascending)
    }

    var body: some View {
        NavigationStack {
            applicationList
            .navigationTitle("Applications")
            .navigationDestination(for: UUID.self) { id in
                ApplicationDetailView(applicationID: id)
                    #if os(iOS)
                    .navigationTransition(.zoom(sourceID: id, in: zoom))
                    #endif
            }
            .searchable(text: $search, prompt: "Company or job title")
            .refreshable { await store.refresh(force: true) }
            .overlay { emptyState }
            .accountButton()
            .toolbar {
                ToolbarItem(placement: .barTrailing) { sortMenu }
                ToolbarSpacer(.fixed, placement: .barTrailing)
                ToolbarItem(placement: .barTrailing) {
                    Button("Add Application", systemImage: "plus") { isAdding = true }
                }
            }
            .sheet(isPresented: $isAdding) {
                AddApplicationView()
                    .macSheetSize(width: 520, height: 640)
            }
            // File > New Application (⌘N) on Mac and iPad keyboards.
            .focusedSceneValue(\.newApplication) { isAdding = true }
            .onChange(of: sortKey) { _, key in ascending = key.defaultAscending }
            // Links from the share sheet: on opening, on coming back to the
            // app, and after the form closes, in case more are waiting.
            .task { openSharedLink() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { openSharedLink() }
            }
            .onChange(of: isAdding) { _, adding in
                if !adding { openSharedLink() }
            }
            .alert("Replace your draft?", isPresented: Binding(get: { sharedLink != nil },
                                                               set: { if !$0 { sharedLink = nil } }),
                   presenting: sharedLink) { link in
                Button("Replace Draft", role: .destructive) { start(from: link) }
                Button("Keep Draft", role: .cancel) {}
            } message: { link in
                Text("You have an unsaved application. Start a new one from the link you shared\(link.host().map { " from \($0)" } ?? "")?")
            }
            .alert("Delete this application?", isPresented: Binding(get: { deleting != nil },
                                                                    set: { if !$0 { deleting = nil } }),
                   presenting: deleting) { app in
                Button("Delete", role: .destructive) { delete(app) }
                Button("Cancel", role: .cancel) {}
            } message: { app in
                Text("\(app.roleTitle) at \(app.companyName) and its timeline will be removed. This can't be undone.")
            }
            .alert("Couldn't delete", isPresented: Binding(get: { deleteError != nil },
                                                           set: { if !$0 { deleteError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
        }
    }

    /// Takes the next link shared to NextStep into the New Application form.
    /// An empty draft takes it straight away; one with something in it asks
    /// first, once the form is closed.
    private func openSharedLink() {
        guard sharedLink == nil else { return }
        let inbox = SharedLinkInbox()
        if drafts.draft.hasContent {
            guard !isAdding, let link = inbox.takeFirst() else { return }
            sharedLink = link
        } else if let link = inbox.takeFirst() {
            start(from: link)
        }
    }

    private func start(from link: URL) {
        drafts.start(from: link)
        isAdding = true
    }

    /// iPhone: each row is a link. Mac: a click selects a row rather than
    /// following a link in it, so the list has a selection, and selecting a
    /// row opens its application. Going back clears the selection.
    @ViewBuilder private var applicationList: some View {
        #if os(macOS)
        List(rows, selection: $openedID) { app in
            row(app)
        }
        .navigationDestination(item: $openedID) { id in
            ApplicationDetailView(applicationID: id)
        }
        #else
        List(rows) { app in
            Button { opened = OpenedApplication(id: app.id) } label: { row(app) }
                .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // A sheet rather than a push, so the list stays behind it, blurred.
        .sheet(item: $opened) { opened in
            ApplicationDetailSheet(applicationID: opened.id)
                .navigationTransition(.zoom(sourceID: opened.id, in: zoom))
        }
        .background { ListHeaderGradient(scrollOffset: scrollOffset).ignoresSafeArea() }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            scrollOffset = offset
        }
        // The list's frame is already inside its bars (title, search, tab bar).
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { visibleRows = $0 }
        #endif
    }

    #if os(iOS)
    private func row(_ app: ApplicationSummary) -> some View {
        ApplicationCard(application: app)
            .matchedTransitionSource(id: app.id, in: zoom) { source in
                source.clipShape(.rect(cornerRadius: ApplicationCard.cornerRadius))
            }
            .scrollFeel(visible: visibleRows)
            .rowActions(onDelete: { deleting = app })
    }
    #else
    private func row(_ app: ApplicationSummary) -> some View {
        ApplicationRow(application: app)
            .rowActions(onDelete: { deleting = app })
    }
    #endif

    private func delete(_ app: ApplicationSummary) {
        Task {
            do {
                try await store.deleteApplication(app.id)
            } catch {
                deleteError = error.localizedDescription
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView()
        } else if store.applications.isEmpty {
            ContentUnavailableView {
                Label("No Applications Yet", systemImage: "tray")
            } description: {
                Text("Tap + to log your first application.")
            } actions: {
                Button("Add Application") { isAdding = true }
                    .buttonStyle(.glassProminent)
            }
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

/// Which application's sheet is open; `sheet(item:)` needs an Identifiable.
private struct OpenedApplication: Identifiable {
    let id: UUID
}

private extension View {
    func rowActions(onDelete: @escaping () -> Void) -> some View {
        // No full swipe: deleting takes the whole timeline, so it always asks first.
        swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }

    /// Cards ease in as they come onto the screen and out as they leave:
    /// slightly smaller, dimmer and tilted back, so the list feels physical.
    /// `visible` is the part of the screen the list shows rows in, in global
    /// coordinates. Reduce Motion keeps only the fade.
    func scrollFeel(visible: CGRect) -> some View {
        modifier(ScrollFeel(visible: visible))
    }
}

/// `scrollTransition` can't tell where a List row is (rows live in UIKit
/// cells), so this measures each card against the visible area itself.
private struct ScrollFeel: ViewModifier {
    var visible: CGRect

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let visible = visible
        let reduceMotion = reduceMotion
        return content.visualEffect { card, proxy in
            let edge = Self.edge(of: proxy.frame(in: .global), in: visible)
            let motion = reduceMotion ? 0 : abs(edge)
            return card
                .scaleEffect(1 - motion * 0.08, anchor: edge < 0 ? .bottom : .top)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : edge * 14), axis: (x: 1, y: 0, z: 0),
                                  anchor: edge < 0 ? .bottom : .top, perspective: 0.6)
                .opacity(1 - abs(edge) * 0.55)
        }
    }

    /// -1 for a card that has slid out the top of `visible`, 1 for one still
    /// below the bottom, 0 while it's fully inside, and in between on the way.
    nonisolated static func edge(of card: CGRect, in visible: CGRect) -> Double {
        guard !visible.isEmpty, card.height > 0 else { return 0 }
        if card.minY < visible.minY {
            return -min((visible.minY - card.minY) / card.height, 1)
        }
        if card.maxY > visible.maxY {
            return min((card.maxY - visible.maxY) / card.height, 1)
        }
        return 0
    }
}

#if os(iOS)
/// An application in the list on iPhone and iPad: the row in its own card,
/// which is what its detail screen zooms open from.
private struct ApplicationCard: View {
    static let cornerRadius: CGFloat = 22

    let application: ApplicationSummary

    var body: some View {
        HStack(spacing: 12) {
            ApplicationRow(application: application)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.secondaryGroupedBackground, in: .rect(cornerRadius: Self.cornerRadius))
        .contentShape(.rect(cornerRadius: Self.cornerRadius))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Self.cornerRadius))
    }
}
#endif

/// The color behind the top of the list. It drifts up at a third of the
/// scroll speed (parallax), its colors shift as the list moves, it fades
/// out by the time a screen's worth has scrolled past, and it stretches
/// when the list is pulled down.
private struct ListHeaderGradient: View {
    var scrollOffset: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let height: CGFloat = 420

    var body: some View {
        let offset = reduceMotion ? 0 : scrollOffset
        // 0 at the top, 1 once the header has scrolled away.
        let progress = min(max(offset / height, 0), 1)
        // Pulled past the top: stretch rather than leave a gap.
        let stretch = max(-offset, 0)
        let t = Float(progress)

        ZStack(alignment: .top) {
            Color.groupedBackground
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    // The middle row sways as the list scrolls.
                    [0, 0.45 + 0.1 * t], [0.5 - 0.15 * t, 0.5], [1, 0.4 - 0.1 * t],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: [
                    Color(red: 0.45, green: 0.58, blue: 1.00), Color(red: 0.62, green: 0.50, blue: 0.98), Color(red: 0.95, green: 0.55, blue: 0.75),
                    Color(red: 0.40, green: 0.80, blue: 0.90).mix(with: .purple, by: Double(progress) * 0.5),
                    Color(red: 0.70, green: 0.62, blue: 1.00),
                    Color(red: 1.00, green: 0.70, blue: 0.55).mix(with: .pink, by: Double(progress) * 0.5),
                    .groupedBackground, .groupedBackground, .groupedBackground,
                ]
            )
            .frame(height: height + stretch)
            .opacity((colorScheme == .dark ? 0.45 : 0.55) * (1 - Double(progress)))
            .offset(y: -min(max(offset, 0), height) / 3)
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

#Preview {
    ApplicationListView().previewDependencies()
}
