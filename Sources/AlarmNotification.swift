import Foundation
import UserNotifications

// Constructing content is side-effect free. Only AppDelegate schedules delivery.
func alarmNotificationContent(for timer: ActiveTimer, calendar: Calendar = .current) -> UNMutableNotificationContent {
    let content = UNMutableNotificationContent()
    content.title = "Time's up"
    content.body = timer.notificationBody(calendar: calendar)
    content.sound = .default
    return content
}
