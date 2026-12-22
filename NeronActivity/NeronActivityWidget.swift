import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NeronActivityBundle: WidgetBundle {
    var body: some Widget {
        NeronLiveActivity()
        NeronHomeWidget()
    }
}

struct NeronLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NeronActivityAttributes.self) { context in
            NeronActivityLockView(state: context.state, stale: context.isStale)
                .activityBackgroundTint(NeronActivityStyle.tint)
                .activitySystemActionForegroundColor(NeronActivityStyle.text)
                .widgetURL(NeronActivityAttributes.link(context.attributes.session))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    NeronActivityFace(size: 40)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    NeronActivityMark(state: context.state, font: .title3.weight(.semibold), width: 72, stale: context.isStale)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    NeronActivityExpandedCenter(state: context.state, stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.thinking {
                        NeronActivityButtons(session: context.attributes.session)
                            .padding(.top, 6)
                    }
                }
            } compactLeading: {
                NeronActivityFace(size: 22)
            } compactTrailing: {
                NeronActivityMark(state: context.state, font: .subheadline.weight(.semibold), width: 42, stale: context.isStale)
            } minimal: {
                if context.state.thinking {
                    NeronActivityFace(size: 20)
                } else {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NeronActivityStyle.gold)
                }
            }
            .widgetURL(NeronActivityAttributes.link(context.attributes.session))
            .keylineTint(NeronActivityStyle.gold)
        }
    }
}
