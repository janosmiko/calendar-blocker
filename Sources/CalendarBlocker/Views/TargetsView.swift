import SwiftUI

/// The mode of one event in each target calendar.
struct TargetsView: View {
    let model: AppModel
    let item: EventItem
    @State private var confirmingID: String?
    @State private var wholeSeries = false

    private var event: EventSnapshot { item.event }
    private var modes: [String: CopyMode] { wholeSeries ? item.seriesModes : item.modes }
    private var preset: [String: CopyMode] { model.overview.presets[event.calendarID] ?? [:] }
    private var sourceName: String {
        model.overview.calendars.first { $0.id == event.calendarID }?.title ?? "this calendar"
    }

    var body: some View {
        VStack(alignment: .leading) {
            if event.occurrence != nil {
                Picker("Copy", selection: $wholeSeries) {
                    Text("This event").tag(false)
                    Text("All events").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: wholeSeries) { confirmingID = nil }
            }
            ForEach(model.overview.targets(for: event.calendarID)) { target in
                ModePicker(target: target, mode: confirmingID == target.id ? .details : modes[target.id] ?? .off) {
                    select($0, target)
                }
                if confirmingID == target.id { confirmation(target) }
            }
            if wholeSeries {
                if !preset.isEmpty, preset != item.seriesModes {
                    Button("Apply preset to all events") { model.applyPresetToSeries(of: event) }
                }
                Text("The app copies the next \(Blocker.seriesDays) days and adds later events while it runs.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if item.modes != preset {
                Button("Save as preset for \(sourceName)") { model.savePreset(from: event) }
            }
        }
    }

    private func select(_ mode: CopyMode, _ target: CalendarInfo) {
        let needsPermission = mode == .details && !model.overview.detailsCalendarIDs.contains(target.id)
        confirmingID = needsPermission ? target.id : nil
        if !needsPermission { model.setMode(mode, target: target.id, event: event, wholeSeries: wholeSeries) }
    }

    private func confirmation(_ target: CalendarInfo) -> some View {
        VStack(alignment: .leading) {
            Text("Everyone who can open \(target.title) can read the title, notes, and guest names.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Allow details in \(target.title)") {
                    confirmingID = nil
                    model.allowDetailsAndCopy(to: target.id, event: event, wholeSeries: wholeSeries)
                }
                Button("Cancel") { confirmingID = nil }
            }
        }
        .font(.callout)
        .padding(8)
        .background(.yellow.opacity(0.2), in: .rect(cornerRadius: 6))
    }
}
