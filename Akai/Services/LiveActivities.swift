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
    static let staleAfter = 15 * 60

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
        guard enabled else { return [:] }
        var fields: [String: Any] = ["activity_stale": Self.staleAfter]
        if remote, let pushToStart {
            fields["push_to_start"] = pushToStart
            fields["activity_type"] = NeronActivityAttributes.typeName
        }
        return fields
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
        settle()
        Task { [weak self] in
            for await activity in Activity<NeronActivityAttributes>.activityUpdates {
                self?.observe(activity)
                self?.settle()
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
        if let current = active(session).first(where: { $0.activityState == .active }) {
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
        let now = Date().timeIntervalSince1970
        for (session, activity) in tidy() {
            if !busy.contains(session), now - activity.content.state.startedAt > 60 {
                finish(session: session, stopped: true)
            } else {
                send(activity)
            }
        }
    }

    private func settle() {
        for activity in tidy().values {
            send(activity)
        }
    }

    @discardableResult
    func tidy() -> [String: Activity<NeronActivityAttributes>] {
        var newest: [String: Activity<NeronActivityAttributes>] = [:]
        var extra: [Activity<NeronActivityAttributes>] = []
        for activity in Activity<NeronActivityAttributes>.activities where Self.live(activity) {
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
        return newest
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
        Activity<NeronActivityAttributes>.activities.filter { $0.attributes.session == session && Self.live($0) }
    }

    private func newest(_ session: String) -> Activity<NeronActivityAttributes>? {
        active(session).max { $0.content.state.startedAt < $1.content.state.startedAt }
    }

    private static func live(_ activity: Activity<NeronActivityAttributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    private func send(_ activity: Activity<NeronActivityAttributes>) {
        guard let token = activity.pushToken else { return }
        upload(Self.hex(token), session: activity.attributes.session, activity: activity.id, force: false)
    }

    private func released(_ session: String) {
        guard active(session).isEmpty else { return }
        forget(session)
    }

    private func observe(_ activity: Activity<NeronActivityAttributes>) {
        guard !observed.contains(activity.id) else { return }
        observed.insert(activity.id)
        let id = activity.id
        let session = activity.attributes.session
        Task { [weak self] in
            for await data in activity.pushTokenUpdates {
                guard let self, self.newest(session)?.id == id else { continue }
                self.upload(Self.hex(data), session: session, activity: id, force: false)
            }
        }
        Task { [weak self] in
            for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
                self?.sent[id] = nil
                self?.observed.remove(id)
                self?.released(session)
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
            var attempt = 0
            while true {
                do {
                    try await client.setLiveActivity(session, token: token)
                    self.problem = nil
                    return
                } catch {
                    attempt += 1
                    if attempt < 3, Self.worthRetry(error), self.sent[activity] == token {
                        try? await Task.sleep(for: .seconds(attempt * 3))
                        if self.sent[activity] == token {
                            continue
                        }
                        return
                    }
                    if self.sent[activity] == token {
                        self.sent[activity] = nil
                    }
                    self.problem = String(localized: "The server did not accept the Live Activity, so it will not update while Neron is closed: \(error.localizedDescription)")
                    AccountStore.shared.handle(error)
                    return
                }
            }
        }
    }

    private func forget(_ session: String) {
        guard let client = AccountStore.shared.client else { return }
        Task {
            try? await client.clearLiveActivity(session)
        }
    }

    private static func worthRetry(_ error: Error) -> Bool {
        guard let error = error as? HubError else { return true }
        switch error {
        case .unauthorized, .notSignedIn:
            return false
        case .server(let status, _, _):
            return status >= 500 || status == 408 || status == 429
        case .invalidResponse:
            return true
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
