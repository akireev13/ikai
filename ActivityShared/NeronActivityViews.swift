#if os(iOS)
import AppIntents
import SwiftUI

enum NeronActivityStyle {
    static let top = color(0x3B3229)
    static let bottom = color(0x070605)
    static let tint = color(0x1A1612)
    static let text = color(0xF1ECE4)
    static let secondary = color(0xA39B90)
    static let gold = color(0xE9BC62)
    static let paper = color(0xFBF8F1)
    static let ink = color(0x070605)
    static let control = color(0x382F28)

    static var fill: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    static func color(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct NeronActivityFace: View {
    let size: CGFloat

    var body: some View {
        Image("activity-face")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct NeronActivityHeadline: View {
    let state: NeronActivityAttributes.ContentState
    var stale = false

    var body: some View {
        if state.thinking && stale {
            Text("Open Neron", tableName: "Activity")
        } else if state.thinking {
            Text("Neron is thinking…", tableName: "Activity")
        } else {
            Text("Done", tableName: "Activity")
        }
    }
}

struct NeronActivityChatTitle: View {
    let state: NeronActivityAttributes.ContentState

    var body: some View {
        let title = state.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            Text("New chat", tableName: "Activity")
        } else {
            Text(verbatim: title)
        }
    }
}

struct NeronActivityTimer: View {
    let state: NeronActivityAttributes.ContentState

    var body: some View {
        Text(timerInterval: state.startDate...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}

struct NeronActivityMark: View {
    let state: NeronActivityAttributes.ContentState
    let font: Font
    let width: CGFloat
    var stale = false

    var body: some View {
        Group {
            if state.thinking && stale {
                Image(systemName: "arrow.up.forward.app")
                    .font(font)
                    .accessibilityLabel(Text("Open Neron", tableName: "Activity"))
            } else if state.thinking {
                NeronActivityTimer(state: state)
                    .font(font)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(font)
                    .accessibilityLabel(Text("Done", tableName: "Activity"))
            }
        }
        .foregroundStyle(NeronActivityStyle.gold)
        .frame(width: width, alignment: .trailing)
    }
}

struct NeronActivityLockView: View {
    let state: NeronActivityAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 12) {
            NeronActivityFace(size: 44)
            VStack(alignment: .leading, spacing: 2) {
                NeronActivityHeadline(state: state, stale: stale)
                    .font(.headline)
                    .foregroundStyle(NeronActivityStyle.text)
                NeronActivityChatTitle(state: state)
                    .font(.subheadline)
                    .foregroundStyle(NeronActivityStyle.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NeronActivityMark(state: state, font: .title2.weight(.semibold), width: 86, stale: stale)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(NeronActivityStyle.fill)
    }
}

struct NeronActivityExpandedCenter: View {
    let state: NeronActivityAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            NeronActivityHeadline(state: state, stale: stale)
                .font(.headline)
                .foregroundStyle(NeronActivityStyle.text)
            NeronActivityChatTitle(state: state)
                .font(.subheadline)
                .foregroundStyle(NeronActivityStyle.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NeronActivityButtons: View {
    let session: String

    var body: some View {
        HStack(spacing: 10) {
            if let url = NeronActivityAttributes.link(session) {
                Link(destination: url) {
                    Text("Open chat", tableName: "Activity")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NeronActivityStyle.ink)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(NeronActivityStyle.paper, in: Capsule())
                }
            }
            Button(intent: StopNeronIntent(session: session)) {
                Text("Stop", tableName: "Activity")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NeronActivityStyle.text)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(NeronActivityStyle.control, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}
#endif
