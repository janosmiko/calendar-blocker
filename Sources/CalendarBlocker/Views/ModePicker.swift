import SwiftUI

struct ModePicker: View {
    let target: CalendarInfo
    let mode: CopyMode
    let select: @MainActor (CopyMode) -> Void

    var body: some View {
        HStack {
            CalendarLabel(calendar: target)
            Spacer()
            Picker(target.title, selection: Binding(get: { mode }, set: select)) {
                Text("Off").tag(CopyMode.off)
                Text("Busy").tag(CopyMode.busy)
                Text("Details").tag(CopyMode.details)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }
}
