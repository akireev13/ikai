import Combine
import SwiftUI

extension NeronFace {
    static func side(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.86, 380), 1)
    }

    static func rest(dark: Bool) -> Double {
        dark ? 0.16 : 0.3
    }
}

private struct FaceScreen<Content: View>: View {
    @ViewBuilder var content: (NeronStage) -> Content

    var body: some View {
        GeometryReader { outer in
            GeometryReader { proxy in
                ZStack {
                    content(stage(proxy.size, outer.safeAreaInsets))
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .ignoresSafeArea()
        }
    }

    private func stage(_ size: CGSize, _ insets: EdgeInsets) -> NeronStage {
        let width = max(size.width - insets.leading - insets.trailing, 1)
        return NeronStage(
            size: size,
            center: CGPoint(x: insets.leading + width / 2, y: size.height / 2),
            side: NeronFace.side(in: CGSize(width: width, height: size.height))
        )
    }
}

struct NeronBackdrop: View {
    var start: Date?
    var thinking: Bool
    var free: Bool
    var still: Bool

    var body: some View {
        let bottom = NeronRoom.shared.bottom
        FaceScreen { stage in
            ScreenBackground()
            NeronFaceLayers(stage: stage, start: start, still: still, mood: NeronMood(thinking: thinking, free: free && bottom <= stage.brow))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NeronEdges: View {
    var start: Date?
    var thinking: Bool
    var still: Bool

    var body: some View {
        GeometryReader { proxy in
            NeronEdgeLayers(size: proxy.size, start: start, still: still, thinking: thinking)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
@Observable
final class NeronRoom {
    static let shared = NeronRoom()
    private(set) var bottom: CGFloat = 0

    func fill(to value: CGFloat) {
        guard abs(value - bottom) > 0.5 else { return }
        Task { @MainActor in
            bottom = value
        }
    }
}

struct NeronBackdropHost: ViewModifier {
    var thinking: Bool
    var free: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var settle: Task<Void, Never>?
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    func body(content: Content) -> some View {
        let still = reduceMotion || lowPower
        content
            .background {
                NeronBackdrop(start: still ? nil : start, thinking: thinking, free: free, still: still)
            }
            .overlay {
                NeronEdges(start: still ? nil : start, thinking: thinking, still: still)
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onChange(of: thinking, initial: true) { _, on in
                settle?.cancel()
                if on {
                    if start == nil {
                        start = .now
                    }
                } else if start != nil {
                    settle = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        guard !Task.isCancelled else { return }
                        start = nil
                    }
                }
            }
    }
}

extension View {
    func neronBackdrop(thinking: Bool, free: Bool) -> some View {
        modifier(NeronBackdropHost(thinking: thinking, free: free))
    }

    func neronSplash() -> some View {
        modifier(NeronSplashHost())
    }
}

extension NeronFace {
    static func isFree(_ messages: [ChatMessage]) -> Bool {
        guard messages.count <= 2 else { return false }
        return messages.allSatisfy { message in
            message.isUser || (message.content.isEmpty && message.tools.isEmpty && message.attachments.isEmpty)
        }
    }
}

struct NeronSplashHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = NeronSplash.claim()

    func body(content: Content) -> some View {
        content
            .overlay {
                if shown, !reduceMotion {
                    FaceScreen { stage in
                        NeronSplashLayers(stage: stage) {
                            shown = false
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                    .onAppear {
                        if PushCenter.shared.opens > 0 {
                            leave()
                        }
                    }
                    .task {
                        try? await Task.sleep(for: .seconds(4))
                        guard !Task.isCancelled else { return }
                        shown = false
                    }
                }
            }
            .onChange(of: PushCenter.shared.opens) { _, _ in
                leave()
            }
    }

    private func leave() {
        guard shown else { return }
        withAnimation(.easeOut(duration: 0.3)) {
            shown = false
        }
    }
}
