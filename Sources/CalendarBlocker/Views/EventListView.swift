import SwiftUI

struct EventListView: View {
    let model: AppModel
    @State private var expandedID: String?

    private var sections: [(day: Date, items: [EventItem])] {
        let today = Calendar.current.startOfDay(for: .now)
        return Dictionary(grouping: model.overview.items) { max(today, Calendar.current.startOfDay(for: $0.event.start)) }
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
                        EventRow(model: model, item: item, isExpanded: expandedID == item.id) {
                            expandedID = expandedID == item.id ? nil : item.id
                        }
                    }
                }
                if model.overview.items.isEmpty {
                    Text("No events in the next \(model.days) days.").foregroundStyle(.secondary).padding(.vertical)
                }
                if model.days < 365 { Button("Show more days", action: model.showMoreDays).padding(.top, 8) }
            }
            .padding(12)
        }
    }
}
