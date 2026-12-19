import Foundation
import KeptCore
import UserNotifications

enum Reminders {
    enum Failure: LocalizedError {
        case bundle, denied

        var errorDescription: String? {
            switch self {
            case .bundle: "Open Kept.app to enable notifications."
            case .denied: "Allow Kept notifications in System Settings to enable reminders."
            }
        }
    }

    static func authorize() async throws {
        guard Bundle.main.bundleIdentifier != nil else { throw Failure.bundle }
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
            throw Failure.denied
        }
    }

    /// Plan only days with work in the current snapshot. Recheck after changes and on a new day.
    static func schedule(settings: ReviewSettings, entries: [Vault.Entry], progress: StudyProgress,
                         now: Date, calendar: Calendar = .current) async throws {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        let ids = (0..<7).map { "kept.review.\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard settings.reminder, await center.notificationSettings().authorizationStatus == .authorized else { return }
        let hour = settings.minuteOfDay / 60
        let minute = settings.minuteOfDay % 60
        for day in ids.indices {
            guard let date = calendar.date(byAdding: .day, value: day, to: now),
                  let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date), time > now,
                  !progress.plan(entries: entries, settings: settings, at: time, calendar: calendar).cards.isEmpty
            else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Kept"
            content.body = "Your cards are ready for review."
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try await center.add(UNNotificationRequest(identifier: ids[day], content: content, trigger: trigger))
        }
    }
}
