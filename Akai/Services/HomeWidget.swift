#if os(iOS)
import UIKit
import WidgetKit

@MainActor
enum HomeWidget {
    private static var last: [String]?

    static func update(_ conversations: [HubSession]) {
        let state = conversations.compactMap { chat -> String? in
            if !chat.runs.isEmpty {
                return chat.id + ":" + chat.runs.map(\.status.rawValue).sorted().joined(separator: ",")
            }
            if !chat.background.isEmpty {
                return chat.id + ":background" + (chat.unread ? ",unread" : "")
            }
            return chat.unread ? chat.id + ":unread" : nil
        } + conversations.prefix(3).map { $0.id + ":" + $0.title }
        guard state != last else { return }
        last = state
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func probe() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
                Task { @MainActor in
                    for _ in 0..<5 {
                        try? await Task.sleep(for: .seconds(5))
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    UIApplication.shared.endBackgroundTask(task)
                }
            }
        }
    }

    static func reload() {
        last = nil
        WidgetCenter.shared.reloadAllTimelines()
    }
}
#endif
