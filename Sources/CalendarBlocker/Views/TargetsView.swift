import SwiftUI

/// The reply to an invitation and the mode of the event in each target calendar.
struct TargetsView: View {
    let model: AppModel
    let item: EventItem
    @State private var confirmingID: String?
    @State var wholeSeries = false

    private var event: EventSnapshot { item.event }
    private var modes: [String: CopyMode] { wholeSeries ? item.seriesModes : item.modes }
    private var preset: [String: CopyMode] { model.overview.presets[event.calendarID] ?? [:] }
    private var sourceName: String {
        model.overview.calendars.first { $0.id == event.calendarID }?.title ?? "this calendar"
    }

    var body: some View {
        VStack(alignment: .leading) {
            if event.occurrence != nil {
                Picker("Apply to", selection: $wholeSeries) {
                    Text("This event").tag(false)
                    Text("All events").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: wholeSeries) { confirmingID = nil }
            }
            if event.canReply {
                ReplyButtons(current: wholeSeries ? nil : event.reply) {
                    model.reply($0, to: event, wholeSeries: wholeSeries)
                }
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
        let needsWarning = mode == .details && !model.overview.detailsCalendarIDs.contains(target.id)
        confirmingID = needsWarning ? target.id : nil
        if !needsWarning { model.setMode(mode, target: target.id, event: event, wholeSeries: wholeSeries) }
    }

    private func confirmation(_ target: CalendarInfo) -> some View {
        DetailsWarning(target: target, sourceName: sourceName, wholeSeries: wholeSeries) {
            confirmingID = nil
            model.setMode(.details, target: target.id, event: event, wholeSeries: wholeSeries, confirmed: true)
        } cancel: {
            confirmingID = nil
        }
    }
}
