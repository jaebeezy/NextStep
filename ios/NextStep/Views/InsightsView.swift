import Charts
import SwiftUI

struct InsightsView: View {
    @Environment(JobStore.self) private var store
    @State private var period: ChartPeriod = .week
    @State private var selectedDate: Date?

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.applications.isEmpty {
                    ContentUnavailableView("Nothing to Chart Yet", systemImage: "chart.bar.xaxis",
                                           description: Text("Insights appear once you log applications."))
                        .padding(.top, 80)
                } else {
                    VStack(spacing: 16) {
                        tiles
                        card("Pipeline", footnote: "Where every application has ended up so far.") {
                            SankeyView(links: store.funnel)
                                .frame(height: 300)
                        }
                        timelineInsights
                        card("By Status", footnote: nil) { statusChart }
                        card("Applications per \(period.rawValue)", footnote: nil) { periodChart }
                    }
                    .padding()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Insights")
            .accountButton()
            .refreshable { await store.refresh(force: true) }
        }
    }

    // MARK: Headline numbers

    private var tiles: some View {
        let s = store.stats
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                      spacing: 12) {
                StatTile(title: "Applied", value: s.map { "\($0.totalApplied)" })
                StatTile(title: "Active", value: s.map { "\($0.activePipeline)" })
                StatTile(title: "Response rate", value: percent(s?.responseRate))
                StatTile(title: "Interview rate", value: percent(s?.interviewRate))
                StatTile(title: "Offer rate", value: percent(s?.offerRate))
                StatTile(title: "Median days to reply",
                         value: s?.medianDaysToResponse.map { $0.formatted(.number.precision(.fractionLength(0...1))) })
            }
            Text("Response rate counts applications sent more than 14 days ago.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func percent(_ value: Double?) -> String? {
        value.map { $0.formatted(.percent.precision(.fractionLength(0))) }
    }

    // MARK: From the timelines

    /// Worked out on the device from every cached timeline.
    private var timelineInsights: some View {
        let apps = store.applications
        let timelines = store.allTimelines
        let timings = InsightQueries.stageTimings(apps, timelines: timelines)
        return Group {
            card("When to Follow Up",
                 footnote: "From how long your replies took. Applications still waiting count only for the days they've waited so far.") {
                ReplyTimingCard(timing: InsightQueries.replyTiming(apps, timelines: timelines),
                                followUps: InsightQueries.followUpEffect(apps, timelines: timelines))
            }
            card("Where You're Losing",
                 footnote: "Applications that ended without an offer, by the last step before the end.") {
                LossesCard(losses: InsightQueries.losses(apps, timelines: timelines))
            }
            card("How Long Processes Take",
                 footnote: "Median time for each stage, from steps that have happened. The small number is how many times it was measured.") {
                StageTimingsCard(timings: timings,
                                 slow: InsightQueries.slowApplications(apps, timelines: timelines, timings: timings))
            }
        }
    }

    // MARK: Charts

    private var statusCounts: [(status: ApplicationStatus, count: Int)] {
        let counts = Dictionary(grouping: store.applications, by: \.displayStatus).mapValues(\.count)
        return ApplicationStatus.allCases.compactMap { s in counts[s].map { (s, $0) } }
    }

    private var statusChart: some View {
        RevealReader { revealed in statusChart(revealed: revealed) }
    }

    /// Bars grow from zero when revealed, on a scale fixed to the final
    /// counts so it doesn't stretch as they grow.
    private func statusChart(revealed: Bool) -> some View {
        let counts = statusCounts
        let most = counts.map(\.count).max() ?? 1
        return Chart(counts, id: \.status) { row in
            BarMark(x: .value("Applications", revealed ? row.count : 0),
                    y: .value("Status", row.status.title),
                    height: .fixed(18))
                .foregroundStyle(row.status.color)
                .clipShape(.rect(cornerRadius: 4))
                .annotation(position: .trailing) {
                    Text("\(row.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .opacity(revealed ? 1 : 0)
                }
        }
        .chartXAxis(.hidden)
        .chartXScale(domain: 0...most, range: .plotDimension(endPadding: 32))
        .frame(height: CGFloat(counts.count) * 32 + 8)
        .revealAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.1))
    }

    /// Day or week bars. Long histories scroll sideways, opening on the most
    /// recent periods; tap a bar to read its count.
    private var periodChart: some View {
        let calendar = Calendar.current
        let rows = ApplicationQueries.counts(store.applications, per: period, calendar: calendar)
        let unit = period.component
        let selected = selectedDate.flatMap { date in
            rows.first { calendar.isDate($0.start, equalTo: date, toGranularity: unit) }
        }
        // The window ends with the current week, so quiet stretches show as
        // gaps, and spans whole weeks so no bar or label is cut in half.
        let end = calendar.dateInterval(of: .weekOfYear, for: .now)?.end ?? .now
        let visibleStart = calendar.date(byAdding: .weekOfYear, value: -period.visibleWeeks, to: end) ?? end
        let start = min(rows.first?.start ?? visibleStart, visibleStart)

        let most = rows.map(\.count).max() ?? 1

        return VStack(alignment: .leading, spacing: 12) {
            Picker("Group by", selection: $period) {
                ForEach(ChartPeriod.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            selectionLabel(selected)

            RevealReader { revealed in
            Chart(rows, id: \.start) { row in
                BarMark(x: .value(period.rawValue, row.start, unit: unit),
                        y: .value("Applications", revealed ? row.count : 0))
                    .foregroundStyle(.tint)
                    .opacity(selected == nil || selected?.start == row.start ? 1 : 0.35)
                    .clipShape(.rect(cornerRadius: 4))
            }
            .chartXSelection(value: $selectedDate)
            // Tap a bar to pin its count; tap it again, or empty space, to clear.
            // A tap works where the default hold-and-drag loses to scrolling.
            .chartGesture { proxy in
                SpatialTapGesture().onEnded { tap in
                    let previous = selected?.start
                    proxy.selectXValue(at: tap.location.x)
                    if let previous, let date = selectedDate,
                       calendar.isDate(previous, equalTo: date, toGranularity: unit) {
                        selectedDate = nil
                    }
                }
            }
            .chartXScale(domain: start...end)
            // Fixed to the final counts, so the axis holds still while bars grow.
            .chartYScale(domain: 0...most)
            .chartScrollableAxes(.horizontal)
            .chartXVisibleDomain(length: end.timeIntervalSince(visibleStart))
            .chartScrollPosition(initialX: visibleStart)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel()
                }
            }
            .frame(height: 200)
            .revealAnimation(.spring(duration: 0.9, bounce: 0.15).delay(0.1))
            }
            .id(period)  // reopen on the latest periods after switching
            .onChange(of: period) { selectedDate = nil }
        }
    }

    /// The tapped bar's count, on a fixed line above the chart so it never
    /// gets clipped by the plot's edges.
    private func selectionLabel(_ selected: (start: Date, count: Int)?) -> some View {
        Group {
            if let selected {
                let day = selected.start.formatted(.dateTime.month(.abbreviated).day())
                let when = period == .day ? day : "Week of \(day)"
                let count = selected.count == 1 ? "1 application" : "\(selected.count) applications"
                Text("\(Text("\(when) · ").foregroundStyle(.secondary))\(Text(count).bold())")
            } else {
                Text("Tap a bar to see its count.").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .contentTransition(.numericText())
    }

    private func card<Content: View>(_ title: String, footnote: String?,
                                     @ViewBuilder content: () -> Content) -> some View {
        InsightCard(title: title, footnote: footnote, content: content)
    }
}

private struct StatTile: View {
    let title: String
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value ?? "—")
                .font(.title.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    InsightsView().previewDependencies()
}
