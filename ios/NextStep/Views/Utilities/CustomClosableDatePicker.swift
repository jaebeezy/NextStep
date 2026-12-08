import SwiftUI

/// A form row like the compact `DatePicker`, except its calendar closes as
/// soon as a day is picked. Paging through months doesn't change the date,
/// so the calendar stays open while browsing. With `includesTime`, a compact
/// time picker sits beside the day.
struct CustomClosableDatePicker: View {
    let title: String
    @Binding var selection: Date
    var range: ClosedRange<Date>
    var includesTime = false

    @State private var isOpen = false

    init(title: String, selection: Binding<Date>, range: ClosedRange<Date>, includesTime: Bool = false) {
        self.title = title
        _selection = selection
        self.range = range
        self.includesTime = includesTime
    }

    init(title: String, selection: Binding<Date>, range: PartialRangeThrough<Date>, includesTime: Bool = false) {
        self.init(title: title, selection: selection, range: .distantPast...range.upperBound,
                  includesTime: includesTime)
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                dayButton
                if includesTime {
                    DatePicker(title, selection: $selection, in: range, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
            }
        }
    }

    private var dayButton: some View {
        Button {
            // Otherwise the text field being edited takes focus back when the
            // calendar closes, and the keyboard pops up again.
            UIApplication.shared.endEditing()
            isOpen = true
        } label: {
            Text(selection, format: .dateTime.month(.abbreviated).day().year())
                .foregroundStyle(isOpen ? Color.accentColor : .primary)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.secondary)
        .accessibilityLabel("\(title), \(selection.formatted(date: .long, time: .omitted))")
        .accessibilityHint("Opens a calendar")
        .popover(isPresented: $isOpen) {
            DatePicker(title, selection: $selection, in: range, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(width: 320)
                .padding()
                .presentationCompactAdaptation(.popover)
                .onChange(of: selection) { isOpen = false }
        }
    }
}

#Preview {
    @Previewable @State var date = Date.now
    Form {
        CustomClosableDatePicker(title: "Applied", selection: $date, range: ...Date.now)
        CustomClosableDatePicker(title: "When", selection: $date, range: Date.now...Date.distantFuture,
                                 includesTime: true)
    }
}
