import UserNotifications

/// Reminds the user to block new invitations.
final class InvitationNotifier: NSObject, UNUserNotificationCenterDelegate, Sendable {
    enum Action: Equatable, Sendable {
        case open(Date)
        case applyPreset(calendarID: String, seriesID: String, start: Date)
    }

    /// An account that syncs again can bring back many invitations at once.
    static let limit = 3
    private static let presetAction = "preset"

    private let handle: @MainActor @Sendable (Action) async -> Void

    init(handle: @escaping @MainActor @Sendable (Action) async -> Void) {
        self.handle = handle
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.presetAction, actions: [
                UNNotificationAction(identifier: Self.presetAction, title: "Apply preset"),
            ], intentIdentifiers: []),
        ])
    }

    func send(_ events: [EventSnapshot], in overview: Overview) async throws {
        guard !events.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        // macOS asks the user only once, at the first new invitation.
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
        for request in Self.requests(events, in: overview) { try await center.add(request) }
    }

    static func requests(_ events: [EventSnapshot], in overview: Overview) -> [UNNotificationRequest] {
        guard let first = events.first else { return [] }
        if events.count > limit {
            return [request("\(events.count) new invitations", "Open the week to block them.", first, category: "")]
        }
        return events.map { event in
            let calendar = overview.calendars.first { $0.id == event.calendarID }?.title ?? ""
            let time = event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            return request("Block this event? \(event.titleText)", "\(time) · \(calendar)", event,
                           category: overview.presets[event.calendarID] == nil ? "" : presetAction)
        }
    }

    private static func request(_ title: String, _ body: String, _ event: EventSnapshot, category: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = ["calendar": event.calendarID, "series": event.seriesID, "start": event.start.timeIntervalSince1970]
        return UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    }

    static func action(_ identifier: String, _ info: [AnyHashable: Any]) -> Action? {
        guard let calendar = info["calendar"] as? String, let series = info["series"] as? String,
              let start = (info["start"] as? Double).map(Date.init(timeIntervalSince1970:)) else { return nil }
        return switch identifier {
        case presetAction: .applyPreset(calendarID: calendar, seriesID: series, start: start)
        case UNNotificationDefaultActionIdentifier: .open(start)
        default: nil
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let action = Self.action(response.actionIdentifier, response.notification.request.content.userInfo) else { return }
        await handle(action)
    }

    /// Without this, macOS hides the reminder while the week window is active.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
