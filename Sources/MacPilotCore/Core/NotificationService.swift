import Foundation
import UserNotifications

@MainActor
final class NotificationService: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var onDeliverSoon: ((String, String) -> Void)?

    init() {
        refreshAuthorization()
    }

    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationAsync()
            return granted
        } catch {
            AppLog.shared.error("Notification authorization failed: \(error.localizedDescription)")
            return false
        }
    }

    func schedule(title: String, body: String, after seconds: TimeInterval, identifier: String = UUID().uuidString) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else {
            AppLog.shared.warning("Notification not scheduled because permission is not granted")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        do {
            try await center.add(request)
            if seconds <= 5 {
                onDeliverSoon?(title, body)
            }
        } catch {
            AppLog.shared.error("Notification schedule failed: \(error.localizedDescription)")
        }
    }

    func cancel(identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    private func refreshAuthorization() {
        Task { await refreshAuthorizationAsync() }
    }

    private func refreshAuthorizationAsync() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }
}
