import SwiftUI

#if os(macOS)
typealias NeronLayerHost = NSView
#else
typealias NeronLayerHost = UIView
#endif

struct NeronStage: Equatable {
    var size: CGSize
    var center: CGPoint
    var side: CGFloat

    var brow: CGFloat {
        let top = NeronFace.lines.first?.boundingRect.minY ?? NeronFace.box.minY
        return center.y - side / 2 + (top - NeronFace.box.minY) * side / NeronFace.box.width
    }

    func frame(_ area: CGRect) -> CGRect {
        let scale = side / NeronFace.box.width
        let rect = CGRect(
            x: center.x - side / 2 + (area.minX - NeronFace.box.minX) * scale,
            y: center.y - side / 2 + (area.minY - NeronFace.box.minY) * scale,
            width: area.width * scale,
            height: area.height * scale
        )
#if os(macOS)
        return CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
#else
        return rect
#endif
    }
}

final class NeronBoard {
    private(set) var stage = NeronStage(size: .zero, center: .zero, side: 1)
    private var placed: [(layer: CALayer, area: CGRect, parent: CALayer)] = []

    static func group() -> CALayer {
        let layer = CALayer()
        layer.allowsGroupOpacity = false
        return layer
    }

    func add(_ image: CGImage?, area: CGRect, to parent: CALayer) -> CALayer {
        let layer = CALayer()
        layer.contents = image
        place(layer, area: area, in: parent)
        return layer
    }

    func place(_ layer: CALayer, area: CGRect, in parent: CALayer) {
        layer.frame = stage.frame(area)
        parent.addSublayer(layer)
        placed.append((layer, area, parent))
    }

    func clear(_ parent: CALayer) {
        placed.removeAll { $0.parent === parent }
        parent.sublayers?.forEach { $0.removeFromSuperlayer() }
    }

    func move(to stage: NeronStage) {
        self.stage = stage
        for item in placed {
            item.layer.frame = stage.frame(item.area)
        }
    }

    static func track(_ keyPath: String, _ times: [Double], over duration: Double, _ value: (Double) -> Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = times.map(value)
        animation.keyTimes = times.map { NSNumber(value: $0 / duration) }
        animation.duration = duration
        animation.calculationMode = .linear
        animation.isRemovedOnCompletion = false
        animation.fillMode = .both
        return animation
    }

    private static let times = [0, 0.02, 0.05, 0.09, 0.13, 0.18, 0.25, 0.33, 0.43, 0.56, 0.72, 0.92, 1.18, 1.5, 2, 2.8, NeronFace.cycle]

    static func beat(_ layer: CALayer, index: Int, from start: Date?, _ value: (Double) -> Double) {
        layer.removeAllAnimations()
        guard let start else {
            layer.opacity = Float(value(NeronFace.pulse(NeronFace.age(of: index, at: 1))))
            return
        }
        layer.opacity = 0
        let animation = track("opacity", times, over: NeronFace.cycle) { value(NeronFace.pulse($0)) }
        let shift = Double(index) / Double(NeronFace.sparks.count) - 1
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        animation.beginTime = now - Date.now.timeIntervalSince(start) + shift * NeronFace.cycle
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        layer.add(animation, forKey: "pulse")
    }

    static func fade(_ layer: CALayer, to level: Float, animated: Bool) {
        let from = layer.presentation()?.opacity ?? layer.opacity
        still { layer.opacity = level }
        guard animated, from != level else {
            layer.removeAnimation(forKey: "fade")
            return
        }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = level
        animation.duration = 0.7
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "fade")
    }

    static func still(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

struct NeronMood: Equatable {
    var thinking: Bool
    var free: Bool

    fileprivate func levels(dark: Bool) -> [Float] {
        if !thinking {
            return [0, Float(NeronFace.rest(dark: dark)), 0, 0, 0]
        }
        if free {
            return [dark ? 1 : 0.45, 0, 0.9, 0, 0.95]
        }
        return [dark ? 0.15 : 0.25, Float(NeronFace.rest(dark: dark)), 0, dark ? 0.03 : 0.33, 0]
    }
}

final class NeronFaceView: NeronLayerHost {
    private let board = NeronBoard()
    private let wall = NeronBoard.group()
    private let soft = NeronBoard.group()
    private let sharp = NeronBoard.group()
    private let haze = NeronBoard.group()
    private let ribbons = NeronBoard.group()
    private var groups: [CALayer] { [wall, soft, sharp, haze, ribbons] }
    private var pulses: [(layer: CALayer, index: Int, value: (Double) -> Double)] = []
    private var dark: Bool?
    private var shown: NeronArt.Key?
    private var wanted: NeronArt.Key?
    private var loading: Task<Void, Never>?
    private var start: Date?
    private var mood: NeronMood?

    override init(frame: CGRect) {
        super.init(frame: frame)
#if os(macOS)
        wantsLayer = true
        layer?.masksToBounds = false
        groups.forEach { layer?.addSublayer($0) }
#else
        isUserInteractionEnabled = false
        groups.forEach { layer.addSublayer($0) }
#endif
        groups.forEach { $0.opacity = 0 }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(stage: NeronStage, scale: CGFloat, dark: Bool, start: Date?, still: Bool, mood: NeronMood) {
        let first = self.dark == nil
        let turned = self.dark != dark
        NeronBoard.still {
            if stage != board.stage {
                board.move(to: stage)
            }
            if turned {
                self.dark = dark
                drop()
                board.clear(soft)
                _ = board.add(NeronArt.soft(dark: dark), area: NeronFace.lightArea, to: soft)
            }
        }
        if start != nil || (still && mood.thinking) {
            let key = NeronArt.Key(side: stage.side, scale: scale, dark: dark)
            if start != self.start {
                self.start = start
                NeronBoard.still { play() }
            }
            load(key)
        } else if !still || mood.thinking == self.mood?.thinking {
            NeronBoard.still { drop() }
        }
        if mood != self.mood || turned {
            fade(to: mood.levels(dark: dark), animated: !first && !turned)
            self.mood = mood
        }
    }

    private func drop() {
        loading?.cancel()
        loading = nil
        wanted = nil
        shown = nil
        start = nil
        pulses = []
        for group in [wall, sharp, haze, ribbons] {
            board.clear(group)
        }
    }

    private func load(_ key: NeronArt.Key) {
        guard key != wanted else { return }
        wanted = key
        loading?.cancel()
        let settle = shown != nil
        loading = Task { [weak self] in
            if settle {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else { return }
            let art = await Task.detached(priority: .userInitiated) { NeronArt.thinking(key) }.value
            guard !Task.isCancelled else { return }
            NeronBoard.still { self?.install(art) }
        }
    }

    private func install(_ art: NeronArt) {
        for group in [wall, sharp, haze, ribbons] {
            board.clear(group)
        }
        shown = art.key
        pulses = []
        let dark = art.key.dark
        let count = NeronFace.sparks.count
        _ = board.add(art.sharp, area: NeronFace.box, to: sharp)
        for (index, image) in art.walls.enumerated() {
            let layer = board.add(image, area: NeronFace.lightArea, to: wall)
            let strong = index < count
            pulses.append((layer, index % count, { level in
                guard dark else { return level }
                let top = pow(max(level - NeronArt.low, 0) / (1 - NeronArt.low), 0.8)
                return strong ? top : min(level / NeronArt.low, 1) * (1 - top)
            }))
        }
        for (index, image) in art.haze.enumerated() {
            let layer = board.add(image, area: NeronFace.lightArea, to: haze)
            pulses.append((layer, index, { NeronFace.Ember(heat: NeronFace.Spark.peak * $0, dark: dark).alpha }))
        }
        for (index, ribbon) in art.ribbons.enumerated() {
            let warm = board.add(ribbon.warm.image, area: ribbon.warm.area, to: ribbons)
            pulses.append((warm, index, { Self.warmth($0, dark: dark) }))
            let hot = board.add(ribbon.hot.image, area: ribbon.hot.area, to: ribbons)
            pulses.append((hot, index, { Self.heat($0) }))
        }
        play()
    }

    nonisolated private static func warmth(_ level: Double, dark: Bool) -> Double {
        let peak = NeronFace.Spark.peak
        let full = NeronFace.Ember(heat: peak * NeronArt.ember, dark: dark).alpha
        return min(NeronFace.Ember(heat: peak * level, dark: dark).alpha / max(full, 0.01), 1)
    }

    nonisolated private static func heat(_ level: Double) -> Double {
        func glow(_ level: Double) -> Double {
            1 - exp(-2.6 * NeronFace.Spark.peak * level)
        }
        return min(max((glow(level) - glow(NeronArt.ember)) / (glow(1) - glow(NeronArt.ember)), 0), 1)
    }

    private func play() {
        for pulse in pulses {
            NeronBoard.beat(pulse.layer, index: pulse.index, from: start, pulse.value)
        }
    }

    private func fade(to levels: [Float], animated: Bool) {
        for (layer, level) in zip(groups, levels) {
            NeronBoard.fade(layer, to: level, animated: animated)
        }
    }
}

final class NeronEdgeView: NeronLayerHost {
    private static let reach: CGFloat = 34

    private let glow = NeronBoard.group()
    private let sparks = NeronFace.sparks.map { _ in NeronBoard.group() }
    private var size = CGSize.zero
    private var dark: Bool?
    private var start: Date?
    private var playing = false
    private var thinking = false

    override init(frame: CGRect) {
        super.init(frame: frame)
#if os(macOS)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(glow)
#else
        isUserInteractionEnabled = false
        layer.masksToBounds = true
        layer.addSublayer(glow)
#endif
        glow.opacity = 0
        sparks.forEach { glow.addSublayer($0) }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(size: CGSize, dark: Bool, start: Date?, still: Bool, thinking: Bool) {
        let on = start != nil || (still && thinking)
        let turned = self.dark != dark
        NeronBoard.still {
            if on, size != self.size || turned || !playing {
                self.size = size
                self.dark = dark
                draw(dark: dark)
            }
            if on, start != self.start || !playing {
                for (index, layer) in sparks.enumerated() {
                    NeronBoard.beat(layer, index: index, from: start) { min($0, 1) }
                }
            } else if !on, playing, !still {
                sparks.forEach { layer in
                    layer.removeAllAnimations()
                    layer.sublayers?.forEach { $0.removeFromSuperlayer() }
                }
            }
        }
        self.start = start
        playing = on || (playing && still)
        if thinking != self.thinking || (thinking && turned) {
            NeronBoard.fade(glow, to: thinking ? (dark ? 0.55 : 0.36) : 0, animated: thinking != self.thinking)
            self.thinking = thinking
        }
    }

    private func draw(dark: Bool) {
        let image = NeronArt.edge(dark: dark)
        for (layer, spark) in zip(sparks, NeronFace.sparks) {
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            for spot in spots(spark) {
                let light = CALayer()
                light.contents = image
                light.opacity = Float(spot.level)
                light.frame = spot.frame
                layer.addSublayer(light)
            }
        }
    }

    private func spots(_ spark: NeronFace.Spark) -> [(frame: CGRect, level: Double)] {
        let depth = Double(spark.row) / Double(NeronFace.count - 1)
        let x = size.width * spark.spot
        let y = size.height * depth
        let tall = CGSize(width: Self.reach, height: size.height * 0.62)
        let wide = CGSize(width: size.width * 0.9, height: Self.reach)
        let places: [(CGPoint, CGSize, Double)] = [
            (CGPoint(x: 0, y: y), tall, 0.45 + 0.55 * (1 - spark.spot)),
            (CGPoint(x: size.width, y: y), tall, 0.45 + 0.55 * spark.spot),
            (CGPoint(x: x, y: 0), wide, 1 - depth / 0.6),
            (CGPoint(x: x, y: size.height), wide, (depth - 0.4) / 0.6),
        ]
        return places.filter { $0.2 > 0 }.map { center, reach, level in
#if os(macOS)
            let middle = CGPoint(x: center.x, y: size.height - center.y)
#else
            let middle = center
#endif
            return (CGRect(x: middle.x - reach.width, y: middle.y - reach.height, width: reach.width * 2, height: reach.height * 2), level)
        }
    }
}

#if os(macOS)
struct NeronEdgeLayers: NSViewRepresentable {
    var size: CGSize
    var start: Date?
    var still: Bool
    var thinking: Bool

    func makeNSView(context: Context) -> NeronEdgeView {
        NeronEdgeView(frame: .zero)
    }

    func updateNSView(_ view: NeronEdgeView, context: Context) {
        view.update(size: size, dark: context.environment.colorScheme == .dark, start: start, still: still, thinking: thinking)
    }
}

struct NeronFaceLayers: NSViewRepresentable {
    var stage: NeronStage
    var start: Date?
    var still: Bool
    var mood: NeronMood

    func makeNSView(context: Context) -> NeronFaceView {
        NeronFaceView(frame: .zero)
    }

    func updateNSView(_ view: NeronFaceView, context: Context) {
        let dark = context.environment.colorScheme == .dark
        view.update(stage: stage, scale: context.environment.displayScale, dark: dark, start: start, still: still, mood: mood)
    }
}
#else
struct NeronEdgeLayers: UIViewRepresentable {
    var size: CGSize
    var start: Date?
    var still: Bool
    var thinking: Bool

    func makeUIView(context: Context) -> NeronEdgeView {
        NeronEdgeView(frame: .zero)
    }

    func updateUIView(_ view: NeronEdgeView, context: Context) {
        view.update(size: size, dark: context.environment.colorScheme == .dark, start: start, still: still, thinking: thinking)
    }
}

struct NeronFaceLayers: UIViewRepresentable {
    var stage: NeronStage
    var start: Date?
    var still: Bool
    var mood: NeronMood

    func makeUIView(context: Context) -> NeronFaceView {
        NeronFaceView(frame: .zero)
    }

    func updateUIView(_ view: NeronFaceView, context: Context) {
        let dark = context.environment.colorScheme == .dark
        view.update(stage: stage, scale: context.environment.displayScale, dark: dark, start: start, still: still, mood: mood)
    }
}
#endif
