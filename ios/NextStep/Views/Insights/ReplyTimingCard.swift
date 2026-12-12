import Charts
import SwiftUI

/// When to follow up: the chance a reply still comes after each day of
/// silence, with the follow-up and give-up days marked.
struct ReplyTimingCard: View {
    let timing: Insight<ReplyTiming>
    let followUps: Insight<FollowUpEffect>
    @State private var selectedDay: Int?
    @Environment(\.isRevealed) private var revealed

    var body: some View {
        switch timing {
        case .needsMore(let have, let need):
            NotEnoughData(have: have, need: need, unit: "replies")
        case .ready(let timing):
            VStack(alignment: .leading, spacing: 12) {
                Text("Most replies come within \(Text(dayText(Double(timing.followUpDay))).bold()), so follow up then. After \(Text(dayText(Double(timing.giveUpDay))).bold()), a reply is unlikely.")
                    .font(.subheadline)
                readout(timing)
                chart(timing)
                followUpLine
            }
        }
    }

    private func chart(_ timing: ReplyTiming) -> some View {
        let selected = selectedDay.flatMap { day in timing.curve.first { $0.day == day } }
        return Chart {
            ForEach(timing.curve, id: \.day) { point in
                LineMark(x: .value("Days since applying", point.day),
                         // Starts flat at 100% and settles to the real curve.
                         y: .value("Chance of a reply", revealed ? point.chance : 1))
                    .interpolationMethod(.stepEnd)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .foregroundStyle(.tint)
            }
            RuleMark(x: .value("Follow up", timing.followUpDay))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(.secondary)
                .opacity(revealed ? 1 : 0)
                .annotation(position: .top, alignment: .trailing) {
                    Text("Follow up").font(.caption2).foregroundStyle(.secondary)
                }
            if timing.giveUpDay != timing.followUpDay {
                RuleMark(x: .value("Unlikely", timing.giveUpDay))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.secondary)
                    .opacity(revealed ? 1 : 0)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Unlikely").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let selected {
                PointMark(x: .value("Days since applying", selected.day),
                          y: .value("Chance of a reply", selected.chance))
                    .symbolSize(64)
                    .foregroundStyle(.tint)
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 0.5, 1]) { value in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let chance = value.as(Double.self) {
                        Text(chance.formatted(.percent.precision(.fractionLength(0))))
                    }
                }
            }
        }
        .chartXAxisLabel("Days since applying")
        .chartXSelection(value: $selectedDay)
        .frame(height: 180)
        .padding(.top, 16)  // room for the rule labels above the plot
        .revealAnimation(.easeOut(duration: 1.2).delay(0.1))
        .accessibilityLabel("Chance a reply still comes, by days since applying")
    }

    /// The selected day's chance, on a fixed line above the chart.
    private func readout(_ timing: ReplyTiming) -> some View {
        Group {
            if let day = selectedDay, let point = timing.curve.first(where: { $0.day == day }) {
                let chance = point.chance.formatted(.percent.precision(.fractionLength(0)))
                Text("\(Text("After \(dayText(Double(day))) · ").foregroundStyle(.secondary))\(Text("\(chance) chance a reply still comes").bold())")
            } else {
                Text("\(pickVerb) the chart to read any day.").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var followUpLine: some View {
        switch followUps {
        case .ready(let effect):
            Label("\(effect.replied) of \(effect.followUps) follow-ups got a reply within 2 weeks.",
                  systemImage: "arrowshape.turn.up.right")
                .font(.subheadline)
        case .needsMore(let have, let need):
            Label("Log follow-ups to see if they help: \(have) of \(need) so far.",
                  systemImage: "arrowshape.turn.up.right")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
