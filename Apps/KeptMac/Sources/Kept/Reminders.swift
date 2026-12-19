import Foundation
import KeptCore
import UserNotifications

@MainActor struct Reminders {
    let authorized: () async -> Bool
    let remove: ([String]) -> Void
    let add: (UNNotificationRequest) async throws -> Void

    private static var appCenter: UNUserNotificationCenter? {
        // An unhosted XCTest runner has a bundle ID but no registered application.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return .current()
    }

    static var system: Self? {
        guard let center = appCenter else { return nil }
        return Self(
            authorized: { await center.notificationSettings().authorizationStatus == .authorized },
            remove: { center.removePendingNotificationRequests(withIdentifiers: $0) },
            add: { try await center.add($0) }
        )
    }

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
        guard let center = appCenter else { throw Failure.bundle }
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw Failure.denied
        }
    }

    private static let ids = (0..<7).map { "kept.review.\($0)" }

    func cancel() { remove(Self.ids) }

    /// Plan only days with work in the current snapshot. Recheck after changes and on a new day.
    func schedule(settings: ReviewSettings, entries: [Vault.Entry], progress: StudyProgress,
                  now: Date, calendar: Calendar = .current, isCurrent: () -> Bool) async throws -> Bool {
        guard settings.reminder else {
            cancel()
            return true
        }
        guard await authorized(), isCurrent() else { return false }
        try Task.checkCancellation()
        cancel()
        let hour = settings.minuteOfDay / 60
        let minute = settings.minuteOfDay % 60
        for day in Self.ids.indices {
            guard isCurrent() else { return false }
            try Task.checkCancellation()
            guard let date = calendar.date(byAdding: .day, value: day, to: now),
                  let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date), time > now,
                  !progress.plan(entries: entries, settings: settings, at: time, calendar: calendar).cards.isEmpty
            else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Kept"
            content.body = "Your cards are ready for review."
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try await add(UNNotificationRequest(identifier: Self.ids[day], content: content, trigger: trigger))
        }
        return true
    }
}
