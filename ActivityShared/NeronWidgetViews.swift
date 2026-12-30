#if os(iOS)
import SwiftUI
import WidgetKit

struct NeronWidgetStyle {
    let dark: Bool

    var text: Color {
        dark ? NeronActivityStyle.text : NeronActivityStyle.color(0x000000)
    }

    var secondary: Color {
        dark ? NeronActivityStyle.secondary : NeronActivityStyle.color(0x5F5C58)
    }

    var gold: Color {
        dark ? NeronActivityStyle.gold : NeronActivityStyle.color(0xA98142)
    }

    var green: Color {
        NeronActivityStyle.color(dark ? 0x7ED39A : 0x4E8465)
    }

    var goldFill: Color {
        gold.opacity(dark ? 0.2 : 0.14)
    }

    var greenFill: Color {
        green.opacity(dark ? 0.18 : 0.14)
    }

    var rule: Color {
        dark ? NeronActivityStyle.color(0xF1ECE4).opacity(0.12) : NeronActivityStyle.color(0x000000).opacity(0.08)
    }

    var background: LinearGradient {
        dark
            ? NeronActivityStyle.fill
            : LinearGradient(colors: [NeronActivityStyle.color(0xFFFFFF), NeronActivityStyle.color(0xE6E5E3)], startPoint: .top, endPoint: .bottom)
    }
}

struct NeronWidgetBackground: View {
    var state: NeronWidgetChat.State?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = NeronWidgetStyle(dark: scheme == .dark)
        Rectangle()
            .fill(style.background)
            .overlay {
                ZStack {
                    if let state {
                        NeronWidgetGlow(state: state, style: style, shape: ContainerRelativeShape(), line: 3)
                    }
                }
                .animation(NeronWidgetMood(state).reveal, value: state)
            }
    }
}

struct NeronWidgetGlow<Outline: InsettableShape>: View {
    let state: NeronWidgetChat.State
    let style: NeronWidgetStyle
    let shape: Outline
    var line: CGFloat = 1.5

    var body: some View {
        switch state {
        case .waiting, .thinking:
            lit(fill: style.goldFill, rim: style.gold.opacity(0.5))
        case .background:
            shape
                .strokeBorder(style.gold, lineWidth: line)
                .widgetAccentable()
        case .unread:
            lit(fill: style.greenFill, rim: style.green.opacity(0.5))
        case .idle:
            EmptyView()
        }
    }

    private func lit(fill: Color, rim: Color) -> some View {
        shape
            .fill(fill)
            .overlay {
                shape.strokeBorder(rim, lineWidth: line)
            }
            .widgetAccentable()
    }
}

enum NeronWidgetMood: String, Codable {
    case calm
    case thinking
    case waiting
    case done

    init(_ snapshot: NeronWidgetSnapshot) {
        self.init(snapshot.status == .ready ? snapshot.lead?.state : nil)
    }

    init(_ state: NeronWidgetChat.State?) {
        switch state {
        case .waiting:
            self = .waiting
        case .thinking, .background:
            self = .thinking
        case .unread:
            self = .done
        case .idle, nil:
            self = .calm
        }
    }

    var lit: Bool {
        self == .waiting || self == .done
    }

    var reveal: Animation {
        lit ? .easeOut(duration: 0.5).delay(0.95) : .default
    }
}

struct NeronWidgetSweep: View {
    let mood: NeronWidgetMood
    let size: CGFloat
    let dark: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            if mood.lit, !still {
                LinearGradient(stops: Self.stops(dark: dark), startPoint: .top, endPoint: .bottom)
                    .frame(width: size, height: size * 0.9)
                    .offset(y: size)
                    .id(mood)
                    .transition(.asymmetric(insertion: .offset(y: size * -2), removal: .identity))
            }
        }
        .frame(width: size, height: size)
        .mask {
            ZStack {
                EllipticalGradient(stops: Self.halo, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: size * 0.8, height: size * 1.08)
                    .offset(y: size * -0.01)
                Canvas { context, canvas in
                    NeronWidgetFace.fit(&context, canvas)
                    for line in NeronFace.lines {
                        context.fill(line, with: .color(.white))
                    }
                }
            }
            .frame(width: size, height: size)
        }
        .animation(.easeInOut(duration: 1.6), value: mood)
    }

    private static let halo: [Gradient.Stop] = [
        Gradient.Stop(color: .white.opacity(0.5), location: 0),
        Gradient.Stop(color: .white.opacity(0.4), location: 0.45),
        Gradient.Stop(color: .white.opacity(0.15), location: 0.75),
        Gradient.Stop(color: .white.opacity(0), location: 1),
    ]

    private static func stops(dark: Bool) -> [Gradient.Stop] {
        let edge = NeronFace.gold(dark: dark)
        let core = NeronFace.color(dark ? 0xFFE7AE : 0xD9AE62)
        let side = dark ? 0.75 : 0.7
        return [
            Gradient.Stop(color: edge.opacity(0), location: 0),
            Gradient.Stop(color: edge.opacity(side), location: 0.3),
            Gradient.Stop(color: core, location: 0.5),
            Gradient.Stop(color: edge.opacity(side), location: 0.7),
            Gradient.Stop(color: edge.opacity(0), location: 1),
        ]
    }
}

struct NeronWidgetFace: View {
    let mood: NeronWidgetMood
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            if mood == .thinking {
                NeronGlow(dark: dark, side: size)
                    .opacity(dark ? 1 : 0.35)
                    .widgetAccentable()
            }
            Canvas { context, canvas in
                Self.fit(&context, canvas)
                let ink = NeronFace.ink(dark: dark)
                for line in NeronFace.lines {
                    context.fill(line, with: ink)
                }
            }
            if mood == .thinking {
                Canvas { context, canvas in
                    Self.fit(&context, canvas)
                    NeronFace.embers(&context, dark: dark)
                }
                .widgetAccentable()
            }
            NeronWidgetSweep(mood: mood, size: size, dark: dark)
                .widgetAccentable()
            ZStack {
                if let color = bubble(dark: dark) {
                    ZStack {
                        Canvas { context, canvas in
                            Self.fit(&context, canvas)
                            NeronFace.bubble(&context, color: color)
                        }
                        .widgetAccentable()
                        Canvas { context, canvas in
                            Self.fit(&context, canvas)
                            NeronFace.bubbleMark(&context, check: mood == .done)
                        }
                    }
                    .id(mood)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
            }
            .animation(mood.reveal, value: mood)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func bubble(dark: Bool) -> Color? {
        switch mood {
        case .calm, .thinking:
            return nil
        case .waiting:
            return NeronFace.gold(dark: dark)
        case .done:
            return NeronFace.green(dark: dark)
        }
    }

    static func fit(_ context: inout GraphicsContext, _ canvas: CGSize) {
        let scale = canvas.width / NeronFace.box.width
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
    }
}

struct NeronWidgetCount: View {
    let count: Int
    let style: NeronWidgetStyle

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : "\(count)")
            .font(.footnote.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(style.dark ? NeronActivityStyle.ink : NeronActivityStyle.paper)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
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
        VStack(spacing: 2) {
            headline
                .font(.headline)
                .foregroundStyle(snapshot.busy ? style.gold : style.text)
                .widgetAccentable(snapshot.busy)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if showsDetail {
                detail
                    .font(.footnote)
                    .foregroundStyle(style.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(NeronWidgetMood(snapshot).reveal, value: NeronWidgetMood(snapshot))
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
            case .background:
                Text("In background…", tableName: "Activity")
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
        VStack(spacing: 3) {
            GeometryReader { proxy in
                NeronWidgetFace(mood: NeronWidgetMood(snapshot), size: min(proxy.size.height, proxy.size.width * 1.1))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            NeronWidgetSummary(snapshot: snapshot, style: style, showsDetail: showsDetail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if !snapshot.unread.isEmpty {
                NeronWidgetCount(count: snapshot.unread.count, style: style)
                    .offset(x: showsDetail ? 2 : 8, y: showsDetail ? -2 : -6)
            }
        }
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
                                .fill(chat.state == .idle && rows[index - 1].state == .idle ? style.rule : .clear)
                                .frame(height: 1)
                                .padding(.vertical, 1.5)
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
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 44, alignment: .leading)
        .background {
            NeronWidgetGlow(state: chat.state, style: style, shape: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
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
        case .background:
            Image(systemName: "ellipsis")
                .font(.footnote.weight(.bold))
                .foregroundStyle(style.gold)
                .widgetAccentable()
                .accessibilityLabel(Text("In background…", tableName: "Activity"))
        case .unread:
            Circle()
                .fill(style.green)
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
