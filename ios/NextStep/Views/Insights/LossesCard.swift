import Charts
import SwiftUI

/// Where you're losing: applications that ended without an offer, by the
/// last step before the end, and how often each kind of interview is passed.
struct LossesCard: View {
    let losses: Insight<LossBreakdown>
    @Environment(\.isRevealed) private var revealed

    var body: some View {
        switch losses {
        case .needsMore(let have, let need):
            NotEnoughData(have: have, need: need, unit: "applications that ended without an offer")
        case .ready(let losses):
            VStack(alignment: .leading, spacing: 12) {
                Text(losses.summary).font(.subheadline)
                chart(losses)
                if !losses.passRates.isEmpty {
                    Divider()
                    Text("Interviews passed").font(.subheadline.bold())
                    ForEach(losses.passRates, id: \.type) { rate in
                        LabeledContent(rate.type.title) {
                            Text("\(rate.passed) of \(rate.total)").monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }

    private func chart(_ losses: LossBreakdown) -> some View {
        let most = losses.rows.map(\.count).max() ?? 1
        // Bars grow from zero on a scale fixed to the final counts.
        return Chart(losses.rows, id: \.stage) { row in
            BarMark(x: .value("Applications", revealed ? row.count : 0),
                    y: .value("Stage", row.stage.title),
                    height: .fixed(18))
                .foregroundStyle(.tint)
                .clipShape(.rect(cornerRadius: 4))
                .annotation(position: .trailing) {
                    Text("\(row.count)").font(.caption).foregroundStyle(.secondary)
                        .opacity(revealed ? 1 : 0)
                }
        }
        .chartXAxis(.hidden)
        .chartXScale(domain: 0...most, range: .plotDimension(endPadding: 32))
        .frame(height: CGFloat(losses.rows.count) * 32 + 8)
        .revealAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.1))
    }
}
