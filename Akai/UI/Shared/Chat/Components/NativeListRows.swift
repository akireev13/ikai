#if os(macOS) || os(iOS)
import SwiftUI

struct NativeRowState: Equatable {
    let message: ChatMessage
    let queued: Bool
    let joining: Bool
    let canRegenerate: Bool
    let editing: Bool
    let locked: Bool
    let width: CGFloat

    var unfinished: Bool {
        !message.done || !message.openPrompts.isEmpty
    }
}

struct NativeListRow {
    static let askedGap: CGFloat = 24

    let id: String
    let state: NativeRowState
    let view: AnyView

    func estimate(width: CGFloat) -> CGFloat {
        let message = state.message
        let text = message.isUser ? message.content : message.visibleContent
        let perLine = max(30, min(max(width, 320), 740) / 8.2)
        let breaks = CGFloat(text.reduce(0) { $1 == "\n" ? $0 + 1 : $0 })
        let lines = ceil(CGFloat(text.count) / perLine) + breaks * 0.5
        let media = CGFloat((message.isUser ? message.attachments : message.allAttachments).count) * 240
        return (message.isUser ? 72 : 80) + lines * 24 + media
    }
}

struct NativeListSurroundings {
    private let colorScheme: ColorScheme
    private let typeSize: DynamicTypeSize
    private let weight: LegibilityWeight?
    private let direction: LayoutDirection
    private let displayScale: CGFloat
    private let locale: Locale
    private let font: Font?
    private let controlSize: ControlSize
    private let enabled: Bool
    private let textScale: CGFloat
    private let windowWidth: CGFloat
    private let viewer: FileViewerPresenter?
    private let openURL: OpenURLAction
    private let raw: EnvironmentValues

    init(_ environment: EnvironmentValues = EnvironmentValues()) {
        colorScheme = environment.colorScheme
        typeSize = environment.dynamicTypeSize
        weight = environment.legibilityWeight
        direction = environment.layoutDirection
        displayScale = environment.displayScale
        locale = environment.locale
        font = environment.font
        controlSize = environment.controlSize
        enabled = environment.isEnabled
        textScale = environment.textScale
        windowWidth = environment.windowWidth
        viewer = environment.fileViewer
        openURL = environment.openURL
        raw = environment
    }

    func wrap(_ content: some View) -> AnyView {
        renderMode < 2 ? AnyView(content.environment(\.self, raw)) : AnyView(chosen(content))
    }

    private func chosen(_ content: some View) -> some View {
        content
            .environment(\.colorScheme, colorScheme)
            .environment(\.dynamicTypeSize, typeSize)
            .environment(\.legibilityWeight, weight)
            .environment(\.layoutDirection, direction)
            .environment(\.displayScale, displayScale)
            .environment(\.locale, locale)
            .environment(\.font, font)
            .environment(\.controlSize, controlSize)
            .environment(\.isEnabled, enabled)
            .environment(\.textScale, textScale)
            .environment(\.windowWidth, windowWidth)
            .environment(\.fileViewer, viewer)
            .environment(\.openURL, openURL)
    }
}

@Observable
final class NativeListModel {
    var following = true
    var near = true
    @ObservationIgnored weak var coordinator: NativeListCoordinator?
    @ObservationIgnored var mark: ChatScrollMark?
}

struct NativeMessageList: View {
    static let enabled = UserDefaults.standard.object(forKey: "AkaiNativeList") == nil || UserDefaults.standard.bool(forKey: "AkaiNativeList")

    let chatKey: String
    let savedMark: ChatScrollMark?
    let onLeave: (ChatScrollMark?, String) -> Void
    let rows: [NativeListRow]
    @State private var model = NativeListModel()
#if os(macOS)
    @State private var insets = EdgeInsets()
#endif

    private var showsJump: Bool {
        !model.following && !model.near
    }

    private var list: some View {
#if os(macOS)
        ZStack {
            NativeMessageTable(rows: rows, savedMark: savedMark, insets: insets, model: model)
                .ignoresSafeArea(edges: .vertical)
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { value in
                    insets = value
                }
        }
#else
        GeometryReader { proxy in
            NativeMessageTable(rows: rows, savedMark: savedMark, insets: proxy.safeAreaInsets, model: model)
                .ignoresSafeArea(edges: .vertical)
        }
#endif
    }

    var body: some View {
        list
            .overlay(alignment: .bottom) {
                ZStack {
                    if showsJump {
                        ScrollToLatestButton {
                            model.coordinator?.jump()
                        }
                        .transition(.opacity.combined(with: .offset(y: 10)))
                    }
                }
                .offset(y: 20)
                .animation(.interpolatingSpring(mass: 1, stiffness: 380, damping: 39), value: showsJump)
            }
            .onDisappear {
#if DEBUG
                ScrollLog.note("native leave \(chatKey) following \(model.following) mark \(model.mark.map { "\($0)" } ?? "none")")
#endif
                onLeave(model.following ? nil : model.mark, chatKey)
            }
    }
}
#endif
