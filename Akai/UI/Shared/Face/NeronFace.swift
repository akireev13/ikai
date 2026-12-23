import Combine
import SwiftUI

extension NeronFace {
    static func side(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.86, 380), 1)
    }

    static func rest(dark: Bool) -> Double {
        dark ? 0.16 : 0.18
    }
}

enum NeronMotion {
    static let period = 2.3

    static func wave(_ phase: Double) -> Double {
        0.3 + 0.7 * pow((1 + cos(2 * .pi * phase)) / 2, 1.5)
    }
}

struct FaceCanvas: View, Equatable {
    enum Paint {
        case ink
        case shadow
    }

    var alphas: [Double]?
    var paint: Paint = .ink
    var dark: Bool

    var body: some View {
        Canvas { context, size in
            let scale = size.width / NeronFace.box.width
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
            let shading: GraphicsContext.Shading = paint == .shadow ? .color(NeronFace.color(0x1A1612)) : NeronFace.ink(dark: dark)
            for (index, line) in NeronFace.lines.enumerated() {
                let alpha = alphas.map { index < $0.count ? $0[index] : 0 } ?? 1
                guard alpha > 0.002 else { continue }
                var lineContext = context
                lineContext.opacity = alpha
                lineContext.fill(line, with: shading)
            }
        }
    }
}

private struct FaceStage {
    var size: CGSize
    var insets: EdgeInsets

    var side: CGFloat {
        NeronFace.side(in: CGSize(width: width, height: size.height))
    }

    var center: CGPoint {
        CGPoint(x: insets.leading + width / 2, y: size.height / 2)
    }

    private var width: CGFloat {
        max(size.width - insets.leading - insets.trailing, 1)
    }
}

private struct FaceScreen<Content: View>: View {
    @ViewBuilder var content: (FaceStage) -> Content

    var body: some View {
        GeometryReader { outer in
            GeometryReader { proxy in
                ZStack {
                    content(FaceStage(size: proxy.size, insets: outer.safeAreaInsets))
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .ignoresSafeArea()
        }
    }
}

private struct FaceSquare<Content: View>: View {
    var stage: FaceStage
    @ViewBuilder var content: (CGFloat, CGFloat) -> Content

    var body: some View {
        let side = stage.side
        content(side, side / 380)
            .frame(width: side, height: side)
            .position(stage.center)
    }
}

struct NeronBackdrop: View {
    var start: Date?
    var thinking: Bool
    var free: Bool
    var still: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        FaceScreen { stage in
            ScreenBackground()
            FaceSquare(stage: stage) { _, unit in
                FaceCanvas(dark: dark)
                    .blur(radius: 7 * unit)
                    .opacity(NeronFace.rest(dark: dark))
            }
            if let start {
                FaceSquare(stage: stage) { side, unit in
                    ZStack {
                        if free {
                            ThinkingWave(start: start, dark: dark, side: side, radius: 1.4 * unit, level: thinking ? 1 : 0)
                                .transition(.opacity)
                        } else {
                            ThinkingWave(start: start, dark: dark, side: side, radius: 7 * unit, level: thinking ? 0.8 : 0)
                                .transition(.opacity)
                        }
                        NeronMask(dark: dark, free: free, unit: unit)
                            .opacity(thinking ? 1 : 0)
                    }
                    .animation(.easeInOut(duration: 0.9), value: thinking)
                    .animation(.easeInOut(duration: 0.9), value: free)
                }
                .transition(.identity)
            } else if still {
                FaceSquare(stage: stage) { side, unit in
                    ZStack {
                        NeronCastLight(color: NeronFace.gold(dark: dark), side: side)
                            .blur(radius: (free ? 1.4 : 7) * unit)
                            .opacity(free ? 0.7 : 0.55)
                        NeronMask(dark: dark, free: free, unit: unit)
                    }
                    .opacity(thinking ? 1 : 0)
                    .animation(.easeInOut(duration: 0.9), value: thinking)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct NeronMask: View {
    var dark: Bool
    var free: Bool
    var unit: CGFloat

    var body: some View {
        ZStack {
            if free {
                FaceCanvas(paint: dark ? .shadow : .ink, dark: dark)
                    .blur(radius: 1.4 * unit)
                    .opacity(dark ? 0.8 : 0.6)
                    .transition(.opacity)
            } else {
                FaceCanvas(paint: dark ? .shadow : .ink, dark: dark)
                    .blur(radius: 7 * unit)
                    .opacity(dark ? 0.5 : 0.35)
                    .transition(.opacity)
            }
        }
    }
}

private struct WaveKey: Hashable {
    var side: CGFloat
    var radius: CGFloat
    var dark: Bool

    var frame: CGRect {
        let scale = side / NeronFace.box.width
        let margin = radius * 3 + 1
        let area = NeronFace.lightBox
        return CGRect(
            x: (area.minX - NeronFace.box.minX) * scale - margin,
            y: (area.minY - NeronFace.box.minY) * scale - margin,
            width: area.width * scale + margin * 2,
            height: area.height * scale + margin * 2
        )
        .integral
    }
}

private struct WaveImage {
    var key: WaveKey
    var image: CGImage
}

@MainActor
private enum WaveImages {
    static var store: [WaveKey: WaveImage] = [:]

    static func make(_ key: WaveKey) -> WaveImage? {
        let frame = key.frame
        let content = NeronCastLight(color: NeronFace.gold(dark: key.dark), side: key.side)
            .blur(radius: key.radius)
            .offset(x: -frame.minX, y: -frame.minY)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipped()
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return renderer.cgImage.map { WaveImage(key: key, image: $0) }
    }
}

private struct ThinkingWave: View {
    var start: Date
    var dark: Bool
    var side: CGFloat
    var radius: CGFloat
    var level: Double
    @State private var light: WaveImage?

    var body: some View {
        let key = WaveKey(side: side, radius: radius, dark: dark)
        WaveLayers(start: start, side: side, dark: dark, light: light, level: level)
            .frame(width: side, height: side)
            .task(id: key) {
                await load(key)
            }
    }

    private func load(_ key: WaveKey) async {
        if let ready = WaveImages.store[key] {
            light = ready
            return
        }
        if light?.key.dark == key.dark {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
        }
        guard let made = WaveImages.make(key) else { return }
        light = made
        if WaveImages.store.count >= 4 {
            WaveImages.store.removeAll()
        }
        WaveImages.store[key] = made
    }
}

#if os(macOS)
private typealias LayerHost = NSView
#else
private typealias LayerHost = UIView
#endif

private final class WaveLayerView: LayerHost {
    private let container = CALayer()
    private let light = CALayer()
    private let wave = CAGradientLayer()
    private var shown: WaveKey?
    private var side: CGFloat = 0
    private var start: Date?
    private var level = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.opacity = 0
        container.addSublayer(light)
        let steps = 96
        wave.colors = (0...steps).map { step in
            CGColor(gray: 0, alpha: NeronMotion.wave(Double(step) / Double(steps) * 3 - 1.5))
        }
        light.mask = wave
#if os(macOS)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(container)
#else
        isUserInteractionEnabled = false
        layer.addSublayer(container)
#endif
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(start: Date, side: CGFloat, dark: Bool, light image: WaveImage?, level: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image, image.key.dark == dark {
            if image.key != shown || side != self.side || start != self.start {
                if image.key != shown {
                    light.contents = image.image
                }
                place(image.key, side: side, start: start)
                shown = image.key
                self.side = side
                self.start = start
            }
        } else {
            light.contents = nil
            shown = nil
        }
        CATransaction.commit()
        fade(to: level)
    }

    private func place(_ key: WaveKey, side: CGFloat, start: Date) {
        let zoom = side / key.side
        let frame = key.frame.applying(CGAffineTransform(scaleX: zoom, y: zoom))
        let period = NeronFace.lightBox.height * side / NeronFace.box.width
        let top = (frame.height - period) / 2
        container.frame = CGRect(x: 0, y: 0, width: side, height: side)
#if os(macOS)
        light.frame = CGRect(x: frame.minX, y: side - frame.maxY, width: frame.width, height: frame.height)
        let from = frame.height - top
        let to = from - period
#else
        light.frame = frame
        let from = top
        let to = from + period
#endif
        wave.bounds = CGRect(x: 0, y: 0, width: frame.width, height: period * 3)
        wave.position = CGPoint(x: frame.width / 2, y: from)
        let animation = CABasicAnimation(keyPath: "position.y")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = NeronMotion.period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        let now = container.convertTime(CACurrentMediaTime(), from: nil)
        animation.beginTime = now - Date.now.timeIntervalSince(start)
        wave.add(animation, forKey: "wave")
    }

    private func fade(to value: Double) {
        guard value != level else { return }
        let from = container.presentation()?.opacity ?? container.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.opacity = Float(value)
        CATransaction.commit()
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = Float(value)
        animation.duration = 0.9
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        container.add(animation, forKey: "fade")
        level = value
    }
}

#if os(macOS)
private struct WaveLayers: NSViewRepresentable {
    var start: Date
    var side: CGFloat
    var dark: Bool
    var light: WaveImage?
    var level: Double

    func makeNSView(context: Context) -> WaveLayerView {
        WaveLayerView(frame: .zero)
    }

    func updateNSView(_ view: WaveLayerView, context: Context) {
        view.update(start: start, side: side, dark: dark, light: light, level: level)
    }
}
#else
private struct WaveLayers: UIViewRepresentable {
    var start: Date
    var side: CGFloat
    var dark: Bool
    var light: WaveImage?
    var level: Double

    func makeUIView(context: Context) -> WaveLayerView {
        WaveLayerView(frame: .zero)
    }

    func updateUIView(_ view: WaveLayerView, context: Context) {
        view.update(start: start, side: side, dark: dark, light: light, level: level)
    }
}
#endif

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
    static let total = 1.0
    private static var shown = false

    static func claim() -> Bool {
        guard !shown else { return false }
        shown = true
        return true
    }

    struct Moment {
        var lines: [Double]
        var face: Double
        var blur: Double
        var cover: Double

        init(_ t: Double, dark: Bool) {
            let settle = NeronFace.smooth(t, 0.5, 0.9)
            lines = (0..<NeronFace.count).map { index in
                let begin = 0.04 + Double(index) * 0.012
                return NeronFace.smooth(t, begin, begin + 0.18)
            }
            face = 1 + (NeronFace.rest(dark: dark) - 1) * settle
            blur = 7 * settle
            cover = 1 - NeronFace.smooth(t, 0.75, NeronSplash.total)
        }
    }
}

private struct NeronSplashView: View {
    var start: Date?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        TimelineView(.animation) { timeline in
            let moment = NeronSplash.Moment(start.map { timeline.date.timeIntervalSince($0) } ?? 0, dark: dark)
            FaceScreen { stage in
                ScreenBackground()
                FaceSquare(stage: stage) { _, unit in
                    FaceCanvas(alphas: moment.lines, dark: dark)
                        .blur(radius: moment.blur * unit)
                        .opacity(moment.face)
                }
            }
            .opacity(moment.cover)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NeronSplashHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = NeronSplash.claim()
    @State private var start: Date?

    func body(content: Content) -> some View {
        content
            .overlay {
                if shown, !reduceMotion {
                    NeronSplashView(start: start)
                        .task {
                            try? await Task.sleep(for: .milliseconds(30))
                            start = .now
                            try? await Task.sleep(for: .seconds(NeronSplash.total))
                            guard !Task.isCancelled else { return }
                            shown = false
                        }
                }
            }
    }
}
