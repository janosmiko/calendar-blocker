import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @AppStorage(Theme.key) private var theme = Theme.system
    @Environment(\.palette) private var palette

    private var fill: Color? { palette.map { Color(hex: $0.accent) } }

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.title) }
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                    .tint(fill)
            } footer: {
                Text("Copies follow their originals only while the app runs.")
            }
            Section {
                Toggle("Hide declined events",
                       isOn: Binding(get: { model.overview.hidesDeclined }, set: model.setHidesDeclined))
                    .tint(fill)
            } footer: {
                Text("A declined event stays visible while it has copies.")
            }
            Section {
                ForEach(model.overview.calendars) { calendar in
                    LabeledContent {
                        toggles(calendar)
                    } label: {
                        CalendarLabel(calendar: calendar)
                    }
                }
            } header: {
                Text("Calendars")
            } footer: {
                Text("Personal calendars receive event details without a warning. For other calendars, the app asks each time. The arrows change the order.")
            }
        }
        .formStyle(.grouped)
    }

    private func toggles(_ calendar: CalendarInfo) -> some View {
        HStack {
            Button("Move \(calendar.title) up", systemImage: "chevron.up") { model.moveCalendar(calendar.id, by: -1) }
                .disabled(calendar.id == model.overview.calendars.first?.id)
            Button("Move \(calendar.title) down", systemImage: "chevron.down") { model.moveCalendar(calendar.id, by: 1) }
                .disabled(calendar.id == model.overview.calendars.last?.id)
            Group {
                Toggle("Show", isOn: Binding(
                    get: { !model.overview.hiddenCalendarIDs.contains(calendar.id) },
                    set: { model.setHidden(!$0, calendarID: calendar.id) }))
                Toggle("Personal", isOn: Binding(
                    get: { model.overview.detailsCalendarIDs.contains(calendar.id) },
                    set: { model.setDetailsAllowed($0, calendarID: calendar.id) }))
                    .disabled(!calendar.isWritable)
            }
            .tint(fill)
        }
        .toggleStyle(.checkbox)
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
    }
}
