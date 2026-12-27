import SwiftUI

struct EventListView: View {
    let model: AppModel
    var isInbox = false
    @State private var expandedID: String?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var items: [EventItem] { isInbox ? model.inbox : model.overview.items }
    private var openID: String? { isInbox ? model.openInboxID : expandedID }

    private var sections: [(day: Date, items: [EventItem])] {
        let today = Calendar.current.startOfDay(for: .now)
        return Dictionary(grouping: items) { max(today, Calendar.current.startOfDay(for: $0.event.start)) }
            .sorted { $0.key < $1.key }
            .map { (day: $0.key, items: $0.value) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(sections, id: \.day) { section in
                    Text(section.day, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.items) { item in
                        EventRow(model: model, item: item, isExpanded: openID == item.id, isInInbox: isInbox) {
                            let id = openID == item.id ? nil : item.id
                            if isInbox { model.openInInbox(id) } else { expandedID = id }
                        }
                        .transition(isInbox ? Motion.move(.trailing, reduced: reducesMotion) : .opacity)
                    }
                }
                if items.isEmpty {
                    Text(isInbox ? "No new events to block." : "No events in the next \(model.days) days.").foregroundStyle(.secondary).padding(.vertical)
                }
                if !isInbox, model.days < 365 { Button("Show more days", action: model.showMoreDays).padding(.top, 8) }
            }
            .padding(12)
            .animation(reducesMotion ? nil : Motion.quick, value: openID)
            .animation(reducesMotion ? nil : Motion.quick, value: items.map(\.id))
        }
    }
}
