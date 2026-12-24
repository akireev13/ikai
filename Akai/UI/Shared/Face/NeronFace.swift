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

extension NeronFace {
    static let eyes = [CGPoint(x: 377, y: 412.5), CGPoint(x: 647, y: 412.5)]
    static let eyeLines = 11...14
}

enum NeronMotion {
    static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func bump(_ t: Double, _ a: Double, _ peak: Double, _ b: Double) -> Double {
        t < peak ? smooth(t, a, peak) : 1 - smooth(t, peak, b)
    }
}

struct FaceCanvas: View, Equatable {
    enum Layer: Equatable {
        case lines([Double]?)
        case eyeLines
        case halo
    }

    enum Paint {
        case ink
        case gold
    }

    var layer: Layer
    var paint: Paint = .ink
    var dark: Bool

    var body: some View {
        Canvas { context, size in
            let scale = size.width / NeronFace.box.width
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
            let shading: GraphicsContext.Shading = paint == .gold ? .color(NeronFace.gold(dark: dark)) : NeronFace.ink(dark: dark)
            switch layer {
            case .lines(let alphas):
                for (index, line) in NeronFace.lines.enumerated() {
                    let alpha = alphas.map { index < $0.count ? $0[index] : 0 } ?? 1
                    guard alpha > 0.002 else { continue }
                    var lineContext = context
                    lineContext.opacity = alpha
                    lineContext.fill(line, with: shading)
                }
            case .eyeLines:
                context.drawLayer { layer in
                    for index in NeronFace.eyeLines where index < NeronFace.lines.count {
                        layer.fill(NeronFace.lines[index], with: shading)
                    }
                    layer.blendMode = .destinationIn
                    layer.drawLayer { mask in
                        for eye in NeronFace.eyes {
                            var spot = mask
                            spot.translateBy(x: eye.x, y: eye.y)
                            spot.scaleBy(x: 1, y: 44.0 / 84.0)
                            spot.fill(
                                Path(ellipseIn: CGRect(x: -84, y: -84, width: 168, height: 168)),
                                with: .radialGradient(
                                    Gradient(stops: [
                                        .init(color: .white, location: 0),
                                        .init(color: .white.opacity(0.85), location: 0.55),
                                        .init(color: .white.opacity(0), location: 1),
                                    ]),
                                    center: .zero,
                                    startRadius: 0,
                                    endRadius: 84
                                )
                            )
                        }
                    }
                }
            case .halo:
                for eye in NeronFace.eyes {
                    context.fill(Path(ellipseIn: CGRect(x: eye.x - 74, y: eye.y - 36, width: 148, height: 72)), with: shading)
                }
            }
        }
    }
}

private struct FaceSquare<Content: View>: View {
    var size: CGSize
    @ViewBuilder var content: (CGFloat, CGFloat) -> Content

    var body: some View {
        let side = NeronFace.side(in: size)
        content(side, side / 380)
            .frame(width: side, height: side)
            .position(x: size.width / 2, y: size.height / 2)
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

enum NeronSplash {
    static let total = 4.8
    private static var shown = false

    static func claim() -> Date? {
        guard !shown else { return nil }
        shown = true
        return .now
    }

    struct Moment {
        var lines: [Double]
        var golds: [Double]
        var face: Double
        var blur: Double
        var eyes: Double
        var cover: Double

        init(_ t: Double, dark: Bool) {
            let settle = NeronMotion.smooth(t, 3.3, 4.4)
            let starts = (0..<NeronFace.count).map { 0.4 + Double($0) * 0.07 }
            if settle > 0 {
                lines = Array(repeating: 1, count: NeronFace.count)
                golds = Array(repeating: 0, count: NeronFace.count)
            } else {
                lines = starts.map { NeronMotion.smooth(t, $0, $0 + 0.25) }
                golds = starts.map { NeronMotion.bump(t, $0, $0 + 0.18, $0 + 0.7) }
            }
            let eyesAt = 0.4 + 12.5 * 0.07
            let glow = t < eyesAt + 1.3 ? NeronMotion.smooth(t, eyesAt, eyesAt + 0.3) : 1 - NeronMotion.smooth(t, eyesAt + 1.3, eyesAt + 1.9)
            eyes = glow * (1 - settle)
            face = 1 + (NeronFace.rest(dark: dark) - 1) * settle
            blur = 7 * settle
            cover = 1 - NeronMotion.smooth(t, 4.2, NeronSplash.total)
        }
    }
}

private struct NeronSplashView: View {
    var start: Date
    var skipped: Double?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            let moment = NeronSplash.Moment(t, dark: dark)
            let leave = skipped.map { 1 - NeronMotion.smooth(t, $0, $0 + 0.4) } ?? 1
            GeometryReader { proxy in
                ZStack {
                    ScreenBackground()
                    FaceSquare(size: proxy.size) { _, unit in
                        ZStack {
                            FaceCanvas(layer: .lines(moment.lines), dark: dark)
                                .blur(radius: moment.blur * unit)
                                .opacity(moment.face)
                            FaceCanvas(layer: .lines(moment.golds), paint: .gold, dark: dark)
                                .blur(radius: 1.4 * unit)
                            FaceCanvas(layer: .eyeLines, paint: .gold, dark: dark)
                                .blur(radius: 1.4 * unit)
                                .opacity(0.8 * moment.eyes)
                            FaceCanvas(layer: .halo, paint: .gold, dark: dark)
                                .blur(radius: 22 * unit)
                                .opacity(0.6 * moment.eyes)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .opacity(moment.cover * leave)
        }
        .accessibilityHidden(true)
    }
}

struct NeronSplashHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date? = NeronSplash.claim()
    @State private var skipped: Double?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let start, !reduceMotion {
                    NeronSplashView(start: start, skipped: skipped)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            leave()
                        }
                        .onAppear {
                            if PushCenter.shared.opens > 0 {
                                leave()
                            }
                        }
                        .task(id: skipped) {
                            let end = skipped.map { $0 + 0.4 } ?? NeronSplash.total
                            let wait = end - Date.now.timeIntervalSince(start)
                            if wait > 0 {
                                try? await Task.sleep(for: .seconds(wait))
                            }
                            guard !Task.isCancelled else { return }
                            self.start = nil
                        }
                }
            }
            .onChange(of: PushCenter.shared.opens) { _, _ in
                leave()
            }
    }

    private func leave() {
        guard let start, skipped == nil else { return }
        skipped = Date.now.timeIntervalSince(start)
    }
}
