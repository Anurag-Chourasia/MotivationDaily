import Foundation
import UserNotifications

protocol NotificationCenterScheduling: Sendable {
    func requestAuthorization() async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingRequests(withIdentifiers identifiers: [String])
}

struct SystemNotificationCenterAdapter: NotificationCenterScheduling {
    func requestAuthorization() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await UNUserNotificationCenter.current().add(request)
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

struct DailyQuoteReminder: Equatable, Sendable {
    let quoteID: String
    let quoteText: String
    let author: String
    let hour: Int
    let minute: Int
}

final class DailyQuoteNotificationScheduler: @unchecked Sendable {
    static let reminderIdentifier = "com.anurag.motivationdaily.daily-quote"
    static let quoteURLUserInfoKey = "quote_url"

    private let center: any NotificationCenterScheduling
    private let lock = NSLock()
    private var generation = 0

    init(center: any NotificationCenterScheduling = SystemNotificationCenterAdapter()) {
        self.center = center
    }

    private func nextGeneration() -> Int {
        lock.lock()
        generation += 1
        let value = generation
        lock.unlock()
        return value
    }

    private func isCurrent(_ expected: Int) -> Bool {
        lock.lock()
        let current = generation == expected
        lock.unlock()
        return current
    }

    @discardableResult
    func scheduleDailyReminder(_ reminder: DailyQuoteReminder) async throws -> Bool {
        guard (0...23).contains(reminder.hour), (0...59).contains(reminder.minute) else {
            return false
        }
        let myGen = nextGeneration()
        let granted = try await center.requestAuthorization()
        guard granted, isCurrent(myGen) else { return false }

        center.removePendingRequests(withIdentifiers: [Self.reminderIdentifier])

        let content = UNMutableNotificationContent()
        content.title = "Daily Motivation"
        content.body = "\"\(reminder.quoteText)\" — \(reminder.author)"
        content.sound = .default
        if let url = AppDeepLinkRouter.quoteURL(forQuoteID: reminder.quoteID) {
            content.userInfo = [Self.quoteURLUserInfoKey: url.absoluteString]
        }

        var components = DateComponents()
        components.hour = reminder.hour
        components.minute = reminder.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.reminderIdentifier,
            content: content,
            trigger: trigger
        )
        try await center.add(request)
        if !isCurrent(myGen) {
            center.removePendingRequests(withIdentifiers: [Self.reminderIdentifier])
            return false
        }
        return true
    }

    func cancelDailyReminder() {
        _ = nextGeneration()
        center.removePendingRequests(withIdentifiers: [Self.reminderIdentifier])
    }

    static func deepLinkURL(from userInfo: [AnyHashable: Any]) -> URL? {
        guard let raw = userInfo[quoteURLUserInfoKey] as? String else { return nil }
        return URL(string: raw)
    }
}
