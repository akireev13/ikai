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

enum WidgetDemo {
    static var isOn: Bool {
        DemoMode.screen == "widget" || more
    }

    static var more: Bool {
        DemoMode.screen == "widget-more"
    }

    static func snapshot(_ json: String) -> NeronWidgetSnapshot {
        NeronWidgetSnapshot.parse(Data(json.utf8)) ?? .offline
    }

    static let thinking = snapshot("""
    {"data": [
      {"id": "c1", "title": "План на неделю", "runs": [{"run_id": "r1", "status": "running"}], "last_active": 1766300000},
      {"id": "c2", "title": "Письмо поставщику", "unread": true, "last_active": 1766299000},
      {"id": "c3", "title": "Счёт для заказчика", "unread": true, "last_active": 1766298000},
      {"id": "c4", "title": "Идеи для отпуска", "last_active": 1766297000},
      {"id": "c5", "title": "Скрытый чат", "hidden": true, "unread": true, "last_active": 1766301000}
    ]}
    """)

    static let background = snapshot("""
    {"data": [
      {"id": "c1", "title": "План на неделю", "background": [{"task_id": "b1", "description": "Сборка"}], "unread": true, "last_active": 1766300000},
      {"id": "c2", "title": "Письмо поставщику", "unread": true, "last_active": 1766299000},
      {"id": "c4", "title": "Идеи для отпуска", "last_active": 1766297000}
    ]}
    """)

    static let mixed = snapshot("""
    {"data": [
      {"id": "c1", "title": "План на неделю", "runs": [{"run_id": "r1", "status": "running"}], "last_active": 1766300000},
      {"id": "c3", "title": "Счёт для заказчика", "background": [{"task_id": "b1", "description": "Сборка"}], "last_active": 1766298000},
      {"id": "c2", "title": "Письмо поставщику", "unread": true, "last_active": 1766299000}
    ]}
    """)

    static let waiting = snapshot("""
    {"sessions": [
      {"id": "c1", "title": "Разобрать почту", "runs": [{"run_id": "r1", "status": "waiting_for_approval"}], "last_active": 1766300000},
      {"id": "c2", "title": "Письмо поставщику", "last_active": 1766299000}
    ]}
    """)

    static let done = snapshot("""
    {"data": [
      {"id": "c2", "title": "Письмо поставщику", "unread": true, "last_active": 1766299000},
      {"id": "c3", "title": "Счёт для заказчика", "unread": true, "last_active": 1766298000},
      {"id": "c6", "title": "", "unread": true, "last_active": 1766297500},
      {"id": "c4", "title": "Идеи для отпуска", "last_active": 1766297000}
    ]}
    """)

    static let idle = snapshot("""
    {"data": [
      {"id": "c4", "title": "Идеи для отпуска", "last_active": 1766297000},
      {"id": "c7", "title": "Рецепт на ужин", "last_active": 1766296000}
    ]}
    """)
}

struct WidgetDemoView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if WidgetDemo.more {
                    HStack(spacing: 16) {
                        tile(small: .signedOut)
                        tile(small: .offline)
                    }
                    tile(medium: WidgetDemo.idle)
                    tile(medium: WidgetDemo.waiting)
                    tile(medium: .signedOut)
                    tile(medium: WidgetDemo.done)
                } else {
                    HStack(spacing: 16) {
                        tile(small: WidgetDemo.thinking)
                        tile(small: WidgetDemo.background)
                    }
                    HStack(spacing: 16) {
                        tile(small: WidgetDemo.done)
                        tile(small: WidgetDemo.waiting)
                    }
                    tile(medium: WidgetDemo.mixed)
                    tile(medium: WidgetDemo.background)
                    HStack(spacing: 16) {
                        tile(small: WidgetDemo.idle)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 64)
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private func tile(small snapshot: NeronWidgetSnapshot) -> some View {
        card(NeronWidgetSmall(snapshot: snapshot), state: snapshot.lead?.state, width: 164)
    }

    private func tile(medium snapshot: NeronWidgetSnapshot) -> some View {
        card(NeronWidgetMedium(snapshot: snapshot), state: nil, width: 344)
    }

    private func card(_ content: some View, state: NeronWidgetChat.State?, width: CGFloat) -> some View {
        content
            .padding(16)
            .frame(width: width, height: 164)
            .background(NeronWidgetBackground(state: state))
            .containerShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}
#endif
