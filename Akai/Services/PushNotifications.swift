import SwiftUI
import UserNotifications
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor
@Observable
final class PushCenter {
    static let shared = PushCenter()
    static let storageKey = "pushNotifications"
    static let delegate = PushDelegate()

    private(set) var enabled: Bool
    private(set) var permission: UNAuthorizationStatus = .notDetermined
    private(set) var registered = false
    private(set) var testing = false
    private(set) var problem: String?
    var testNote: String?
    var openRequest: String?
    private(set) var opens = 0

    @ObservationIgnored private var token: String?
    @ObservationIgnored private var asking = false
    @ObservationIgnored private var offSent = false

    init() {
        enabled = UserDefaults.standard.object(forKey: Self.storageKey) as? Bool ?? true
    }

    static var environment: String {
#if DEBUG
        return "sandbox"
#else
        return "production"
#endif
    }

    static var platform: String {
#if os(iOS)
        return "ios"
#else
        return "macos"
#endif
    }

    var serverReady: Bool? {
        SpeechCapabilities.shared.flag("hub_push")
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        testNote = nil
        UserDefaults.standard.set(on, forKey: Self.storageKey)
        Task {
            if on {
                await start()
            } else {
                await stop()
            }
        }
    }

    func start() async {
#if DEBUG
        if DemoMode.isOn {
            return
        }
#endif
        let center = UNUserNotificationCenter.current()
        permission = await center.notificationSettings().authorizationStatus
        guard AccountStore.shared.isSignedIn else { return }
        guard enabled else {
            if !offSent {
                await stop()
            }
            return
        }
        if permission == .notDetermined {
            guard !asking else { return }
            asking = true
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            asking = false
            permission = await center.notificationSettings().authorizationStatus
        }
        guard allowed else { return }
#if os(iOS)
        UIApplication.shared.registerForRemoteNotifications()
#else
        NSApplication.shared.registerForRemoteNotifications()
#endif
    }

    private var allowed: Bool {
#if os(iOS)
        return permission == .authorized || permission == .provisional || permission == .ephemeral
#else
        return permission == .authorized || permission == .provisional
#endif
    }

    func received(token: String) {
        self.token = token
        Task {
            await register()
        }
    }

    func failed(_ error: Error) {
        registered = false
#if os(iOS)
        problem = String(localized: "iPhone did not give Neron an address for notifications: \(error.localizedDescription)")
#else
        problem = String(localized: "This Mac did not give Neron an address for notifications: \(error.localizedDescription)")
#endif
    }

    private func register() async {
        guard enabled, let token, let client = AccountStore.shared.client else { return }
        var fields: [String: Any] = [
            "token": token,
            "topic": Bundle.main.bundleIdentifier ?? "dev.kireyeu.ikai",
            "environment": Self.environment,
            "platform": Self.platform,
        ]
#if os(iOS)
        fields.merge(LiveActivities.shared.registration) { current, _ in current }
#endif
        do {
            let state = try await client.registerPush(fields)
            guard enabled else { return }
            registered = true
            problem = nil
            if let badge = state.badge {
                setBadge(badge)
            }
        } catch {
            registered = false
#if os(iOS)
            problem = String(localized: "The server did not register this iPhone for notifications: \(error.localizedDescription)")
#else
            problem = String(localized: "The server did not register this Mac for notifications: \(error.localizedDescription)")
#endif
            AccountStore.shared.handle(error)
        }
    }

    func refreshRegistration() {
        guard token != nil, enabled else { return }
        Task {
            await register()
        }
    }

    private func stop() async {
        registered = false
        problem = nil
        setBadge(0)
        guard let client = AccountStore.shared.client else { return }
        do {
            try await client.unregisterPush()
            offSent = true
        } catch {
            offSent = false
            AccountStore.shared.handle(error)
            if !enabled {
                testNote = String(localized: "The server could not be reached. Notifications will be turned off there when Neron opens next time.")
            }
        }
    }

    func signedOut() {
#if os(iOS)
        LiveActivities.shared.endAll()
#endif
        registered = false
        problem = nil
        offSent = false
        token = nil
        openRequest = nil
        testNote = nil
        setBadge(0)
    }

    func sendTest() async {
        guard let client = AccountStore.shared.client, !testing else { return }
        testing = true
        testNote = nil
        defer { testing = false }
        do {
            try await client.testPush()
            testNote = String(localized: "Sent. The notification will arrive in a few seconds.")
        } catch HubError.server(let status, let code, let message) {
            switch (status, code) {
            case (503, _), (_, "push_unavailable"):
                testNote = String(localized: "Your Neron server cannot send notifications yet.")
            case (409, _), (_, "push_not_registered"):
#if os(iOS)
                testNote = String(localized: "This iPhone is not registered for notifications yet. Close Neron and open it again, then try once more.")
#else
                testNote = String(localized: "This Mac is not registered for notifications yet. Quit Neron and open it again, then try once more.")
#endif
                await start()
            case (502, _), (_, "push_refused"):
                let reason = message ?? ""
                testNote = reason.isEmpty ? String(localized: "Apple did not accept the notification.") : String(localized: "Apple did not accept the notification: \(reason)")
            default:
                testNote = HubError.server(status: status, code: code, message: message).localizedDescription
            }
        } catch {
            AccountStore.shared.handle(error)
            testNote = error.localizedDescription
        }
    }

    func setBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(max(0, count)) { _ in }
#if os(macOS)
        NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
#endif
    }

    func presentation(session: String?, event: String?) -> UNNotificationPresentationOptions {
        if event == "badge" {
            return [.badge]
        }
        if let session, ConversationStore.shared.isShowing(session) {
            return [.badge]
        }
        return [.banner, .list, .sound, .badge]
    }

    func open(_ session: String?) {
        guard let session, !session.isEmpty else { return }
        opens += 1
        openRequest = session
    }

    func openSystemSettings() {
#if os(iOS)
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
#else
        let id = Bundle.main.bundleIdentifier ?? ""
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") else { return }
        NSWorkspace.shared.open(url)
#endif
    }
}

final class PushDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        let session = info["session"] as? String
        let event = info["event"] as? String
        DispatchQueue.main.async {
            let options = MainActor.assumeIsolated { () -> UNNotificationPresentationOptions in
#if os(macOS)
                Task {
                    await ConversationStore.shared.loadConversations()
                }
#endif
                return PushCenter.shared.presentation(session: session, event: event)
            }
            completionHandler(options)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let session = response.notification.request.content.userInfo["session"] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                PushCenter.shared.open(session)
            }
            completionHandler()
        }
    }
}

#if os(iOS)
final class PushAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = PushCenter.delegate
        LiveActivities.shared.watch()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushCenter.shared.received(token: deviceToken.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushCenter.shared.failed(error)
    }
}
#else
final class PushAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = PushCenter.delegate
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushCenter.shared.received(token: deviceToken.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushCenter.shared.failed(error)
    }
}
#endif
