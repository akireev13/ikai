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
    static let step = 0.058

    static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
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

struct NeronBackdrop: View {
    var start: Date?
    var thinking: Bool
    var free: Bool
    var still: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { proxy in
            ZStack {
                ScreenBackground()
                FaceSquare(size: proxy.size) { _, unit in
                    FaceCanvas(dark: dark)
                        .blur(radius: 7 * unit)
                        .opacity(NeronFace.rest(dark: dark))
                }
                if let start {
                    FaceSquare(size: proxy.size) { side, unit in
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
                    FaceSquare(size: proxy.size) { _, unit in
                        ZStack {
                            NeronCastLight(color: NeronFace.gold(dark: dark), unit: unit)
                                .blur(radius: (free ? 1.4 : 7) * unit)
                                .opacity(free ? 0.7 : 0.55)
                            NeronMask(dark: dark, free: free, unit: unit)
                        }
                        .opacity(thinking ? 1 : 0)
                        .animation(.easeInOut(duration: 0.9), value: thinking)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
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
    var scale: CGFloat
    var dark: Bool
}

private struct WaveSprite: Identifiable {
    var id: Int
    var key: WaveKey
    var image: CGImage
    var frame: CGRect
}

@MainActor
private enum WaveSprites {
    static var store: [WaveKey: [WaveSprite]] = [:]

    static func make(_ index: Int, key: WaveKey) -> WaveSprite? {
        let unit = key.side / NeronFace.box.width
        let design = key.side / 380
        let bounds = NeronFace.lightBounds(index..<index + 1)
        let margin = ((key.radius + 3 * design) * 3).rounded(.up) + 1
        let minX = ((bounds.minX - NeronFace.box.minX) * unit - margin).rounded(.down)
        let minY = ((bounds.minY - NeronFace.box.minY) * unit - margin).rounded(.down)
        let maxX = ((bounds.maxX - NeronFace.box.minX) * unit + margin).rounded(.up)
        let maxY = ((bounds.maxY - NeronFace.box.minY) * unit + margin).rounded(.up)
        let frame = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let content = NeronCastLight(rows: index..<index + 1, color: NeronFace.gold(dark: key.dark), unit: design)
            .frame(width: key.side, height: key.side)
            .blur(radius: key.radius)
            .offset(x: -frame.minX, y: -frame.minY)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipped()
        let renderer = ImageRenderer(content: content)
        renderer.scale = key.scale
        guard let image = renderer.cgImage else { return nil }
        return WaveSprite(id: index, key: key, image: image, frame: frame)
    }
}

private struct ThinkingWave: View {
    var start: Date
    var dark: Bool
    var side: CGFloat
    var radius: CGFloat
    var level: Double
    @State private var sprites: [WaveSprite] = []

    var body: some View {
        let key = WaveKey(side: side, radius: radius, scale: 1, dark: dark)
        WaveLayers(start: start, key: key, sprites: sprites, level: level)
            .frame(width: side, height: side)
            .task(id: key) {
                await load(key)
            }
    }

    private func load(_ key: WaveKey) async {
        if let ready = WaveSprites.store[key] {
            sprites = ready
            return
        }
        if sprites.contains(where: { $0.key.dark == key.dark }) {
            try? await Task.sleep(for: .milliseconds(200))
        }
        var made: [WaveSprite] = []
        for index in 0..<NeronFace.count {
            guard !Task.isCancelled else { return }
            if let sprite = WaveSprites.make(index, key: key) {
                made.append(sprite)
                sprites = made
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
        if WaveSprites.store.count >= 4 {
            WaveSprites.store.removeAll()
        }
        WaveSprites.store[key] = made
    }
}

#if os(macOS)
private typealias LayerHost = NSView
#else
private typealias LayerHost = UIView
#endif

private final class WaveLayerView: LayerHost {
    private let container = CALayer()
    private var layers: [Int: CALayer] = [:]
    private var shown: [Int: WaveSprite] = [:]
    private var start: Date?
    private var key: WaveKey?
    private var level = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.allowsGroupOpacity = false
        container.opacity = 0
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

    func update(start: Date, key: WaveKey, sprites: [WaveSprite], level: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if start != self.start || key.dark != self.key?.dark {
            layers.values.forEach { $0.removeFromSuperlayer() }
            layers = [:]
            shown = [:]
            self.start = start
        }
        self.key = key
        for sprite in sprites where sprite.key.dark == key.dark && shown[sprite.id]?.key != sprite.key {
            let layer = layers[sprite.id] ?? add(sprite.id, start: start)
            layer.contents = sprite.image
            layer.contentsScale = sprite.key.scale
            shown[sprite.id] = sprite
        }
        place(side: key.side)
        CATransaction.commit()
        fade(to: level)
    }

    private func add(_ index: Int, start: Date) -> CALayer {
        let layer = CALayer()
        layer.opacity = 0
        container.addSublayer(layer)
        layer.add(wave(index, start: start), forKey: "wave")
        layers[index] = layer
        return layer
    }

    private func place(side: CGFloat) {
        container.frame = CGRect(x: 0, y: 0, width: side, height: side)
        for (id, layer) in layers {
            guard let sprite = shown[id] else { continue }
            let zoom = side / sprite.key.side
            let frame = CGRect(x: sprite.frame.minX * zoom, y: sprite.frame.minY * zoom, width: sprite.frame.width * zoom, height: sprite.frame.height * zoom)
#if os(macOS)
            layer.frame = CGRect(x: frame.minX, y: side - frame.maxY, width: frame.width, height: frame.height)
#else
            layer.frame = frame
#endif
        }
    }

    private func wave(_ index: Int, start: Date) -> CAKeyframeAnimation {
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [0, 1, 0, 0]
        animation.keyTimes = [0, 0.11, 0.3, 1]
        animation.timingFunctions = [ease, ease, CAMediaTimingFunction(name: .linear)]
        animation.duration = NeronMotion.period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        let now = container.convertTime(CACurrentMediaTime(), from: nil)
        animation.beginTime = now - Date.now.timeIntervalSince(start) + Double(index) * NeronMotion.step
        return animation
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
    var key: WaveKey
    var sprites: [WaveSprite]
    var level: Double

    func makeNSView(context: Context) -> WaveLayerView {
        WaveLayerView(frame: .zero)
    }

    func updateNSView(_ view: WaveLayerView, context: Context) {
        view.update(start: start, key: key, sprites: sprites, level: level)
    }
}
#else
private struct WaveLayers: UIViewRepresentable {
    var start: Date
    var key: WaveKey
    var sprites: [WaveSprite]
    var level: Double

    func makeUIView(context: Context) -> WaveLayerView {
        WaveLayerView(frame: .zero)
    }

    func updateUIView(_ view: WaveLayerView, context: Context) {
        view.update(start: start, key: key, sprites: sprites, level: level)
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
                    .ignoresSafeArea()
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

    static func claim() -> Date? {
        guard !shown else { return nil }
        shown = true
        return .now
    }

    struct Moment {
        var lines: [Double]
        var face: Double
        var blur: Double
        var cover: Double

        init(_ t: Double, dark: Bool) {
            let settle = NeronMotion.smooth(t, 0.5, 0.9)
            lines = (0..<NeronFace.count).map { index in
                let begin = 0.04 + Double(index) * 0.012
                return NeronMotion.smooth(t, begin, begin + 0.18)
            }
            face = 1 + (NeronFace.rest(dark: dark) - 1) * settle
            blur = 7 * settle
            cover = 1 - NeronMotion.smooth(t, 0.75, NeronSplash.total)
        }
    }
}

private struct NeronSplashView: View {
    var start: Date
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        TimelineView(.animation) { timeline in
            let moment = NeronSplash.Moment(timeline.date.timeIntervalSince(start), dark: dark)
            GeometryReader { proxy in
                ZStack {
                    ScreenBackground()
                    FaceSquare(size: proxy.size) { _, unit in
                        FaceCanvas(alphas: moment.lines, dark: dark)
                            .blur(radius: moment.blur * unit)
                            .opacity(moment.face)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .opacity(moment.cover)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NeronSplashHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date? = NeronSplash.claim()

    func body(content: Content) -> some View {
        content
            .overlay {
                if let start, !reduceMotion {
                    NeronSplashView(start: start)
                        .ignoresSafeArea()
                        .task {
                            let wait = NeronSplash.total - Date.now.timeIntervalSince(start)
                            if wait > 0 {
                                try? await Task.sleep(for: .seconds(wait))
                            }
                            guard !Task.isCancelled else { return }
                            self.start = nil
                        }
                }
            }
    }
}
