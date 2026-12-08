import SwiftUI

/// A date-only form row like the compact `DatePicker`, except its calendar
/// closes as soon as a day is picked. Paging through months doesn't change
/// the date, so the calendar stays open while browsing.
struct CustomClosableDatePicker: View {
    let title: String
    @Binding var selection: Date
    var range: PartialRangeThrough<Date>

    @State private var isOpen = false

    var body: some View {
        LabeledContent(title) {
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
}

#Preview {
    @Previewable @State var date = Date.now
    Form {
        CustomClosableDatePicker(title: "Applied", selection: $date, range: ...Date.now)
    }
}
