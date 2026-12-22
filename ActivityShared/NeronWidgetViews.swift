#if os(iOS)
import SwiftUI
import WidgetKit

struct NeronWidgetStyle {
    let dark: Bool

    var text: Color {
        dark ? NeronActivityStyle.text : NeronActivityStyle.color(0x000000)
    }

    var secondary: Color {
        dark ? NeronActivityStyle.secondary : NeronActivityStyle.color(0x6E6E73)
    }

    var gold: Color {
        dark ? NeronActivityStyle.gold : NeronActivityStyle.color(0xB8862E)
    }

    var rule: Color {
        dark ? NeronActivityStyle.color(0xF1ECE4).opacity(0.12) : NeronActivityStyle.color(0x000000).opacity(0.08)
    }

    var background: LinearGradient {
        dark
            ? NeronActivityStyle.fill
            : LinearGradient(colors: [NeronActivityStyle.color(0xFBF8F2), NeronActivityStyle.color(0xF4EFE6)], startPoint: .top, endPoint: .bottom)
    }
}

struct NeronWidgetBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(NeronWidgetStyle(dark: scheme == .dark).background)
    }
}

enum NeronWidgetMood {
    case calm
    case thinking
    case waiting
    case done

    init(_ snapshot: NeronWidgetSnapshot) {
        guard snapshot.status == .ready else {
            self = .calm
            return
        }
        switch snapshot.lead?.state {
        case .waiting:
            self = .waiting
        case .thinking:
            self = .thinking
        case .unread:
            self = .done
        case .idle, nil:
            self = .calm
        }
    }
}

struct NeronWidgetFace: View {
    private struct Spot {
        let center: CGPoint
        let radius: CGFloat
    }

    private static let eyes = NeronFace.eyes.map { Spot(center: CGPoint(x: $0.x, y: $0.y + 44), radius: 104) }
    private static let mouth = [Spot(center: CGPoint(x: 512, y: 712), radius: 180)]

    let mood: NeronWidgetMood
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            if let accent = accent(dark: dark) {
                Canvas { context, canvas in
                    Self.fit(&context, canvas)
                    Self.glow(&context, spots: accent.spots, color: accent.color)
                }
                .widgetAccentable()
            }
            Canvas { context, canvas in
                Self.fit(&context, canvas)
                let ink = NeronFace.ink(dark: dark)
                for line in NeronFace.lines {
                    context.fill(line, with: ink)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func accent(dark: Bool) -> (spots: [Spot], color: Color)? {
        switch mood {
        case .calm:
            return nil
        case .thinking:
            return (Self.eyes, NeronFace.gold(dark: dark))
        case .waiting:
            return (Self.mouth, NeronFace.gold(dark: dark))
        case .done:
            return (Self.eyes, NeronFace.color(dark ? 0x7ED39A : 0x3E8E5A))
        }
    }

    private static func fit(_ context: inout GraphicsContext, _ canvas: CGSize) {
        let scale = canvas.width / NeronFace.box.width
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
    }

    private static func glow(_ context: inout GraphicsContext, spots: [Spot], color: Color) {
        for spot in spots {
            var halo = context
            halo.translateBy(x: spot.center.x, y: spot.center.y)
            halo.scaleBy(x: 1, y: 0.45)
            halo.fill(
                Path(ellipseIn: CGRect(x: -spot.radius, y: -spot.radius, width: spot.radius * 2, height: spot.radius * 2)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: color.opacity(0.9), location: 0),
                        .init(color: color.opacity(0.65), location: 0.55),
                        .init(color: color.opacity(0), location: 1),
                    ]),
                    center: .zero,
                    startRadius: 0,
                    endRadius: spot.radius
                )
            )
        }
    }
}

struct NeronWidgetCount: View {
    let count: Int
    let style: NeronWidgetStyle

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : "\(count)")
            .font(.subheadline.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(style.dark ? NeronActivityStyle.ink : NeronActivityStyle.paper)
            .padding(.horizontal, 8)
            .frame(minWidth: 26, minHeight: 26)
            .background(style.gold, in: Capsule())
            .widgetAccentable()
            .accessibilityLabel(Text("Unread: \(count)", tableName: "Activity"))
    }
}

struct NeronWidgetSummary: View {
    let snapshot: NeronWidgetSnapshot
    let style: NeronWidgetStyle
    var showsDetail = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            headline
                .font(.headline)
                .foregroundStyle(snapshot.busy ? style.gold : style.text)
                .widgetAccentable(snapshot.busy)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if showsDetail {
                detail
                    .font(.subheadline)
                    .foregroundStyle(style.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var headline: some View {
        switch snapshot.status {
        case .signedOut:
            Text("Neron", tableName: "Activity")
        case .offline:
            Text("No connection", tableName: "Activity")
        case .ready:
            switch snapshot.lead?.state {
            case .waiting:
                Text("Waiting for you", tableName: "Activity")
            case .thinking:
                Text("Thinking…", tableName: "Activity")
            case .unread:
                Text("Done", tableName: "Activity")
            case .idle, nil:
                Text("All read", tableName: "Activity")
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch snapshot.status {
        case .signedOut:
            Text("Sign in to the app", tableName: "Activity")
        case .offline:
            Text("Will update by itself", tableName: "Activity")
        case .ready:
            if let lead = snapshot.lead {
                NeronWidgetTitle(chat: lead)
            } else {
                Text("Ask Neron", tableName: "Activity")
            }
        }
    }
}

struct NeronWidgetTitle: View {
    let chat: NeronWidgetChat

    var body: some View {
        if chat.title.isEmpty {
            Text("New chat", tableName: "Activity")
        } else {
            Text(verbatim: chat.title)
        }
    }
}

struct NeronWidgetSmall: View {
    let snapshot: NeronWidgetSnapshot
    var showsDetail = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = NeronWidgetStyle(dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                NeronWidgetFace(mood: NeronWidgetMood(snapshot), size: 44)
                Spacer(minLength: 4)
                if !snapshot.unread.isEmpty {
                    NeronWidgetCount(count: snapshot.unread.count, style: style)
                }
            }
            Spacer(minLength: 6)
            NeronWidgetSummary(snapshot: snapshot, style: style, showsDetail: showsDetail)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct NeronWidgetMedium: View {
    let snapshot: NeronWidgetSnapshot
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = NeronWidgetStyle(dark: scheme == .dark)
        let rows = snapshot.status == .ready ? snapshot.rows(3) : []
        HStack(alignment: .top, spacing: 14) {
            NeronWidgetSmall(snapshot: snapshot, showsDetail: rows.isEmpty)
                .frame(maxWidth: rows.isEmpty ? .infinity : 104)
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, chat in
                        if index > 0 {
                            Rectangle()
                                .fill(style.rule)
                                .frame(height: 1)
                        }
                        if let url = NeronActivityAttributes.link(chat.id) {
                            Link(destination: url) {
                                NeronWidgetRow(chat: chat, style: style)
                            }
                        } else {
                            NeronWidgetRow(chat: chat, style: style)
                        }
                    }
                    if rows.count < 3 {
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

struct NeronWidgetRow: View {
    let chat: NeronWidgetChat
    let style: NeronWidgetStyle

    var body: some View {
        HStack(spacing: 8) {
            mark
                .frame(width: 16, height: 16)
            NeronWidgetTitle(chat: chat)
                .font(.subheadline.weight(chat.state == .idle ? .regular : .semibold))
                .foregroundStyle(chat.state == .idle ? style.secondary : style.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var mark: some View {
        switch chat.state {
        case .waiting:
            Image(systemName: "questionmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(style.gold)
                .widgetAccentable()
                .accessibilityLabel(Text("Waiting for you", tableName: "Activity"))
        case .thinking:
            Image(systemName: "ellipsis")
                .font(.footnote.weight(.bold))
                .foregroundStyle(style.gold)
                .widgetAccentable()
                .accessibilityLabel(Text("Thinking…", tableName: "Activity"))
        case .unread:
            Circle()
                .fill(style.gold)
                .frame(width: 8, height: 8)
                .widgetAccentable()
                .accessibilityLabel(Text("Done", tableName: "Activity"))
        case .idle:
            Circle()
                .strokeBorder(style.secondary.opacity(0.6), lineWidth: 1)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
    }
}
#endif
