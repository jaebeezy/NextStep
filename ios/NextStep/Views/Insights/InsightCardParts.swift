import SwiftUI

/// What an insight card shows until there's enough history to say anything.
struct NotEnoughData: View {
    let have: Int
    let need: Int
    let unit: String

    var body: some View {
        Label("Not enough data yet: \(have) of \(need) \(unit).", systemImage: "hourglass")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

/// "Same day", "1 day", "6 days", rounded to whole days.
func dayText(_ days: Double) -> String {
    let whole = Int(days.rounded())
    return switch whole {
    case 0: "Same day"
    case 1: "1 day"
    default: "\(whole) days"
    }
}
