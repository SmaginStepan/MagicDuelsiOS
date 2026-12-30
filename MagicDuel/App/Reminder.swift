import DuelEngine
import UIKit
import UserNotifications

/// The reminder of the duel of the day (Android's Reminder.kt), for players who asked for it: one notification on
/// the day after the last visit, about the time they played (`at`), and then none until they have been back. It is
/// planned on the phone; nothing goes through a server.
///
/// The app plans it when the game goes out of sight and calls it off when the game comes back.
final class Reminder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminder()
    private static let ID = "duel_of_the_day"

    /// The hours a reminder may come in, in minutes of the day: nobody is woken by it.
    private static let EARLIEST = 10 * 60
    private static let LATEST = 20 * 60 + 30

    /// Whether the phone lets the game show notifications, as last seen (`refresh`).
    private(set) var allowed = false
    /// A reminder was tapped and the game hasn't opened the duel of the day's card for it yet.
    private var tapped = false
    var onTap: (() -> Void)? {
        didSet { deliverTap() }
    }

    private var center: UNUserNotificationCenter { .current() }

    /// Called as the app starts, so that a tap that opens the game is heard.
    func start() {
        center.delegate = self
        refresh()
    }

    func refresh(_ done: (() -> Void)? = nil) {
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
                done?()
            }
        }
    }

    /// Asks the player to let the game show notifications. Once they have refused, the phone doesn't ask any more:
    /// the game's page in Settings opens instead.
    func ask() {
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                if settings.authorizationStatus == .notDetermined {
                    self?.center.requestAuthorization(options: [.alert, .sound]) { _, _ in self?.refresh() }
                } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
    }

    /// When to remind a player who leaves the game at `now`: tomorrow about the same time, but by day.
    static func at(_ now: Date, _ calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = min(max(time.hour! * 60 + time.minute!, EARLIEST), LATEST)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: tomorrow)!
    }

    /// Plans the reminder, in the game's language. Its text is fixed now, so it names the opponent of the day it
    /// will arrive. `soon` (Debug builds) brings it in that many seconds instead.
    func plan(_ str: Strings, soon: Double = 0) {
        let now = Date()
        let calendar = Calendar.current
        let when = soon > 0 ? now.addingTimeInterval(soon) : Reminder.at(now)
        let local = when.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: when))
        let mage = DailyCalendar.mage(Int64((local / 86400).rounded(.down)))
        let content = UNMutableNotificationContent()
        content.title = str("day_title")
        content.body = String(format: str("remind_text_fmt"), str.array("daily_names")[DailyMage.allCases.firstIndex(of: mage)!], Economy.DUEL_REWARD)
        content.sound = .default
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: when)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        center.add(UNNotificationRequest(identifier: Reminder.ID, content: content, trigger: trigger))
    }

    /// Calls off the planned reminder and clears one that is showing.
    func callOff() {
        center.removePendingNotificationRequests(withIdentifiers: [Reminder.ID])
        center.removeDeliveredNotifications(withIdentifiers: [Reminder.ID])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            self.tapped = true
            self.deliverTap()
            completionHandler()
        }
    }

    private func deliverTap() {
        guard tapped, let onTap else { return }
        tapped = false
        onTap()
    }
}
