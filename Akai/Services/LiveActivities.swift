#if os(iOS)
import ActivityKit
import Foundation
import UIKit

@MainActor
@Observable
final class LiveActivities {
    static let shared = LiveActivities()
    static let storageKey = "liveActivities"
    static let remoteKey = "liveActivitiesRemote"

    private(set) var enabled: Bool
    private(set) var remote: Bool
    private(set) var allowed = true
    private(set) var problem: String?

    @ObservationIgnored private(set) var pushToStart: String?
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var observed: Set<String> = []
    @ObservationIgnored private var sent: [String: String] = [:]

    init() {
        enabled = UserDefaults.standard.object(forKey: Self.storageKey) as? Bool ?? true
        remote = UserDefaults.standard.object(forKey: Self.remoteKey) as? Bool ?? true
    }

    var registration: [String: Any] {
        guard enabled, remote, let pushToStart else { return [:] }
        return ["push_to_start": pushToStart, "activity_type": NeronActivityAttributes.typeName]
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        problem = nil
        UserDefaults.standard.set(on, forKey: Self.storageKey)
        if !on {
            endAll()
        }
        PushCenter.shared.refreshRegistration()
    }

    func setRemote(_ on: Bool) {
        remote = on
        UserDefaults.standard.set(on, forKey: Self.remoteKey)
        PushCenter.shared.refreshRegistration()
    }

    func refreshAllowed() {
        allowed = ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func watch() {
        refreshAllowed()
        NeronActivityHooks.stop = { session in
            await LiveActivities.shared.stop(session)
        }
        guard !watching else { return }
        watching = true
        for activity in Activity<NeronActivityAttributes>.activities {
            observe(activity)
        }
        tidy()
        Task { [weak self] in
            for await activity in Activity<NeronActivityAttributes>.activityUpdates {
                self?.observe(activity)
                self?.tidy()
            }
        }
        if #available(iOS 17.2, *) {
            Task { [weak self] in
                for await data in Activity<NeronActivityAttributes>.pushToStartTokenUpdates {
                    let token = Self.hex(data)
                    guard let self, token != self.pushToStart else { continue }
                    self.pushToStart = token
                    PushCenter.shared.refreshRegistration()
                }
            }
        }
        Task { [weak self] in
            for await info in ActivityAuthorizationInfo().activityEnablementUpdates {
                self?.allowed = info
            }
        }
    }

    func begin(session: String, title: String) {
#if DEBUG
        if DemoMode.isOn {
            return
        }
#endif
        refreshAllowed()
        guard enabled, allowed, !session.isEmpty, !session.hasPrefix("draft-") else { return }
        if let current = active(session).first {
            observe(current)
            if let token = current.pushToken {
                upload(Self.hex(token), session: session, activity: current.id, force: true)
            }
            return
        }
        let state = NeronActivityAttributes.ContentState(phase: "thinking", startedAt: Date().timeIntervalSince1970, title: Self.short(title))
        do {
            let activity = try Activity.request(attributes: NeronActivityAttributes(session: session), content: ActivityContent(state: state, staleDate: nil), pushType: .token)
            problem = nil
            observe(activity)
        } catch {
            problem = String(localized: "iPhone did not show the Live Activity: \(error.localizedDescription)")
        }
    }

    func finish(session: String, stopped: Bool) {
        let list = active(session)
        guard !list.isEmpty else { return }
        for activity in list {
            var state = activity.content.state
            state.phase = "done"
            let policy: ActivityUIDismissalPolicy = stopped ? .immediate : .after(Date().addingTimeInterval(15 * 60))
            Task {
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: policy)
            }
        }
        forget(session)
    }

    func seen(_ session: String) {
        for activity in Activity<NeronActivityAttributes>.activities where activity.attributes.session == session && activity.activityState == .ended {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func reconcile(busy: Set<String>) {
        tidy()
        let now = Date().timeIntervalSince1970
        for activity in Activity<NeronActivityAttributes>.activities where activity.activityState == .active {
            let session = activity.attributes.session
            guard !busy.contains(session), now - activity.content.state.startedAt > 60 else { continue }
            finish(session: session, stopped: true)
        }
    }

    func tidy() {
        var newest: [String: Activity<NeronActivityAttributes>] = [:]
        var extra: [Activity<NeronActivityAttributes>] = []
        for activity in Activity<NeronActivityAttributes>.activities where activity.activityState == .active {
            let session = activity.attributes.session
            guard let kept = newest[session] else {
                newest[session] = activity
                continue
            }
            if activity.content.state.startedAt > kept.content.state.startedAt {
                newest[session] = activity
                extra.append(kept)
            } else {
                extra.append(activity)
            }
        }
        for activity in extra {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func endAll() {
        for activity in Activity<NeronActivityAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        sent = [:]
    }

    func stop(_ session: String) async {
        finish(session: session, stopped: true)
        await ConversationStore.shared.stopRuns(in: session)
    }

    private func active(_ session: String) -> [Activity<NeronActivityAttributes>] {
        Activity<NeronActivityAttributes>.activities.filter { $0.attributes.session == session && $0.activityState == .active }
    }

    private func observe(_ activity: Activity<NeronActivityAttributes>) {
        guard !observed.contains(activity.id) else { return }
        observed.insert(activity.id)
        let id = activity.id
        let session = activity.attributes.session
        Task { [weak self] in
            for await data in activity.pushTokenUpdates {
                self?.upload(Self.hex(data), session: session, activity: id, force: false)
            }
        }
        Task { [weak self] in
            for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
                self?.sent[id] = nil
                self?.observed.remove(id)
                break
            }
        }
    }

    private func upload(_ token: String, session: String, activity: String, force: Bool) {
        guard force || sent[activity] != token, let client = AccountStore.shared.client else { return }
        sent[activity] = token
        let awake = Self.stayAwake()
        Task {
            defer {
                UIApplication.shared.endBackgroundTask(awake)
            }
            do {
                try await client.setLiveActivity(session, token: token)
                self.problem = nil
            } catch {
                if self.sent[activity] == token {
                    self.sent[activity] = nil
                }
                self.problem = String(localized: "The server did not accept the Live Activity, so it will not update while Neron is closed: \(error.localizedDescription)")
                AccountStore.shared.handle(error)
            }
        }
    }

    private func forget(_ session: String) {
        guard let client = AccountStore.shared.client else { return }
        Task {
            try? await client.clearLiveActivity(session)
        }
    }

    private static func stayAwake() -> UIBackgroundTaskIdentifier {
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Live Activity") {
            UIApplication.shared.endBackgroundTask(task)
        }
        return task
    }

    private static func short(_ title: String) -> String {
        let line = title.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 60 ? String(trimmed.prefix(60)) + "…" : trimmed
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
#endif
