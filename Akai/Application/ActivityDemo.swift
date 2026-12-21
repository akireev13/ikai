#if DEBUG && os(iOS)
import ActivityKit
import SwiftUI

enum ActivityDemo {
    static var isOn: Bool {
        DemoMode.screen == "activity"
    }

    static let thinking = NeronActivityAttributes.ContentState(phase: "thinking", startedAt: Date().timeIntervalSince1970 - 42, title: "Письмо поставщику")
    static let done = NeronActivityAttributes.ContentState(phase: "done", startedAt: Date().timeIntervalSince1970 - 300, title: "Счёт для заказчика")

    @MainActor
    static func start() {
        guard isOn, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for activity in Activity<NeronActivityAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        _ = try? Activity.request(attributes: NeronActivityAttributes(session: "c1"), content: ActivityContent(state: thinking, staleDate: nil), pushType: nil)
    }
}

struct ActivityDemoView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    NeronActivityFace(size: 22)
                    Spacer()
                    NeronActivityMark(state: ActivityDemo.thinking, font: .subheadline.weight(.semibold), width: 42)
                }
                .padding(.horizontal, 12)
                .frame(width: 240, height: 37)
                .background(Color.black, in: Capsule())

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        NeronActivityFace(size: 40)
                        NeronActivityExpandedCenter(state: ActivityDemo.thinking)
                        NeronActivityMark(state: ActivityDemo.thinking, font: .title3.weight(.semibold), width: 72)
                    }
                    NeronActivityButtons(session: "c1")
                }
                .padding(18)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))

                HStack(spacing: 10) {
                    NeronActivityFace(size: 40)
                    NeronActivityExpandedCenter(state: ActivityDemo.done)
                    NeronActivityMark(state: ActivityDemo.done, font: .title3.weight(.semibold), width: 40)
                }
                .padding(18)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))

                NeronActivityLockView(state: ActivityDemo.thinking)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                NeronActivityLockView(state: ActivityDemo.done)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 70)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}
#endif
