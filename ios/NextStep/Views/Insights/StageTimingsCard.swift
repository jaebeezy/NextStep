import Charts
import SwiftUI

/// How long processes take: the usual length of each stage, and the live
/// applications that have waited clearly longer than that.
struct StageTimingsCard: View {
    let timings: StageTimings
    let slow: [SlowApplication]

    /// Only stages measured often enough to mean something.
    private var rows: [StageTimings.Row] {
        timings.rows.filter { $0.count >= InsightQueries.minimumStageSamples }
    }

    var body: some View {
        if rows.isEmpty {
            NotEnoughData(have: timings.rows.map(\.count).max() ?? 0,
                          need: InsightQueries.minimumStageSamples, unit: "replies")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                chart
                Divider()
                if slow.isEmpty {
                    Label("Nothing is taking longer than usual.", systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Taking longer than usual").font(.subheadline.bold())
                    ForEach(slow) { wait in
                        NavigationLink {
                            ApplicationDetailView(applicationID: wait.id)
                        } label: {
                            row(wait)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var chart: some View {
        Chart(rows, id: \.stage) { row in
            BarMark(x: .value("Median days", row.medianDays),
                    y: .value("Stage", row.stage.title),
                    height: .fixed(18))
                .foregroundStyle(.tint)
                .clipShape(.rect(cornerRadius: 4))
                .annotation(position: .trailing) {
                    Text("\(Text(dayText(row.medianDays)).foregroundStyle(.secondary)) \(Text("· \(row.count)").foregroundStyle(.tertiary))")
                        .font(.caption)
                }
        }
        .chartXAxis(.hidden)
        .chartXScale(range: .plotDimension(endPadding: 72))
        .frame(height: CGFloat(rows.count) * 32 + 8)
    }

    private func row(_ wait: SlowApplication) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(wait.roleTitle) · \(wait.companyName)").font(.subheadline).lineLimit(1)
                Text(wait.caption).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(.rect)
    }
}
