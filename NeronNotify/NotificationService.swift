import UserNotifications
import WidgetKit

final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        WidgetCenter.shared.reloadAllTimelines()
        contentHandler(request.content)
    }
}
