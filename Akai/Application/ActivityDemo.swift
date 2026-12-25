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
    static let two = WidgetDemo.snapshot("""
    {"data": [
      {"id": "c1", "title": "План на неделю и список дел", "runs": [{"run_id": "r1", "status": "running"}], "last_active": 1766300000},
      {"id": "c2", "title": "Поиск новых материалов для склада", "runs": [{"run_id": "r2", "status": "running"}], "last_active": 1766299000},
      {"id": "c4", "title": "Идеи для отпуска", "last_active": 1766297000}
    ]}
    """)

    static let many = WidgetDemo.snapshot("{\"data\": [" + (0..<12).map { "{\"id\": \"m\($0)\", \"title\": \"Письмо поставщику\", \"unread\": true, \"last_active\": \(1766299000 - $0)}" }.joined(separator: ",") + "]}")

    var body: some View {
        VStack(spacing: 10) {
            if WidgetDemo.more {
                HStack(spacing: 10) {
                    card(NeronWidgetSmall(snapshot: Self.two), Self.two.lead?.state, 176, 176, 19)
                    card(NeronWidgetSmall(snapshot: WidgetDemo.done), WidgetDemo.done.lead?.state, 176, 176, 19)
                }
                HStack(spacing: 10) {
                    card(NeronWidgetSmall(snapshot: WidgetDemo.waiting), WidgetDemo.waiting.lead?.state, 148, 148, 16)
                    card(NeronWidgetSmall(snapshot: WidgetDemo.idle), nil, 148, 148, 16)
                }
                HStack(spacing: 10) {
                    card(NeronWidgetSmall(snapshot: .offline), nil, 164, 164, 16)
                    card(NeronWidgetSmall(snapshot: Self.many), Self.many.lead?.state, 164, 164, 16)
                }
                card(NeronWidgetMedium(snapshot: .signedOut), nil, 378, 176, 19)
            } else {
                card(NeronWidgetMedium(snapshot: Self.two), nil, 378, 176, 19)
                card(NeronWidgetMedium(snapshot: WidgetDemo.waiting), nil, 378, 176, 19)
                card(NeronWidgetMedium(snapshot: Self.many), nil, 344, 164, 16)
                card(NeronWidgetMedium(snapshot: WidgetDemo.mixed), nil, 321, 148, 16)
            }
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(.systemGray4))
        .ignoresSafeArea()
    }

    private func card(_ content: some View, _ state: NeronWidgetChat.State?, _ width: CGFloat, _ height: CGFloat, _ margin: CGFloat) -> some View {
        content
            .padding(margin)
            .frame(width: width, height: height)
            .background(NeronWidgetBackground(state: state))
            .containerShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
#endif
