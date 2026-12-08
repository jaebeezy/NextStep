import Charts
import SwiftUI

struct InsightsView: View {
    @Environment(JobStore.self) private var store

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
                        card("By Status", footnote: nil) { statusChart }
                        card("Applications per Week", footnote: nil) { weeklyChart }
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

    // MARK: Charts

    private var statusCounts: [(status: ApplicationStatus, count: Int)] {
        let counts = Dictionary(grouping: store.applications, by: \.displayStatus).mapValues(\.count)
        return ApplicationStatus.allCases.compactMap { s in counts[s].map { (s, $0) } }
    }

    private var statusChart: some View {
        Chart(statusCounts, id: \.status) { row in
            BarMark(x: .value("Applications", row.count),
                    y: .value("Status", row.status.title),
                    height: .fixed(18))
                .foregroundStyle(row.status.color)
                .clipShape(.rect(cornerRadius: 4))
                .annotation(position: .trailing) {
                    Text("\(row.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
        }
        .chartXAxis(.hidden)
        .frame(height: CGFloat(statusCounts.count) * 32 + 8)
    }

    private var weeklyChart: some View {
        Chart(ApplicationQueries.weeklyCounts(store.applications), id: \.week) { row in
            BarMark(x: .value("Week", row.week, unit: .weekOfYear),
                    y: .value("Applications", row.count))
                .foregroundStyle(.tint)
                .clipShape(.rect(cornerRadius: 4))
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel()
            }
        }
        .frame(height: 180)
    }

    private func card<Content: View>(_ title: String, footnote: String?,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            if let footnote {
                Text(footnote).font(.caption).foregroundStyle(.secondary)
            }
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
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
