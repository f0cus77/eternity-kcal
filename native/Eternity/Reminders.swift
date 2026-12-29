import Foundation
import UserNotifications

// MARK: - Připomínky

/// Klepnutí na připomínku. Může přijít dřív, než appka naběhne, proto se drží, dokud si ho nevyzvedne.
enum QuickLog {
    static let notification = Notification.Name("EternityQuickLog")
    private static var pending = false

    static func route() {
        pending = true
        NotificationCenter.default.post(name: notification, object: nil)
    }

    static func take() -> Bool {
        defer { pending = false }
        return pending
    }
}

/// Připomínky „zapiš jídlo“ na pár dní dopředu. Termín se přeskočí, když jídlo přibylo krátce před ním.
enum Reminders {
    private static let slots: [(hour: Int, minute: Int, title: String, body: String)] = [
        (9, 30, "Snídaně?", "Co sis dal ráno? Zapiš to, dokud si to pamatuješ."),
        (13, 0, "Oběd zapsaný?", "Vyfoť talíř nebo napiš, co bylo. Zabere to pár vteřin."),
        (16, 30, "Svačina", "Něco malého mezi tím? I to se počítá."),
        (20, 0, "Večeře", "Zapiš večeři, ať den sedí, než půjdeš spát.")
    ]
    private static let prefix = "eternity.reminder."

    static func reschedule(lastMeal: Date?) {
        // snímky a testy: systémová žádost by zakryla obrazovku
        if Launch.demo != nil || Launch.has("-resetNative") { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { schedule(center, lastMeal: lastMeal) }
                }
            case .denied:
                return
            default:
                schedule(center, lastMeal: lastMeal)
            }
        }
    }

    private static func schedule(_ center: UNUserNotificationCenter, lastMeal: Date?) {
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            let calendar = Calendar.current
            let now = Date()
            for day in 0..<5 {
                guard let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) else { continue }
                for slot in slots {
                    guard let fire = calendar.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: date), fire > now else { continue }
                    // jídlo zapsané v posledních 2,5 h před termínem → připomínka není potřeba
                    if let lastMeal, lastMeal <= fire, fire.timeIntervalSince(lastMeal) < 2.5 * 3600 { continue }
                    let content = UNMutableNotificationContent()
                    content.title = slot.title
                    content.body = slot.body
                    content.sound = .default
                    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                    let id = prefix + "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)-\(slot.hour)"
                    center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                }
            }
        }
    }
}

/// Klepnutí na připomínku otevře rovnou zápis jídla.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { QuickLog.route() }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // v otevřené appce připomínku neukazovat
        completionHandler([])
    }
}
