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

private final class NeronBoard {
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
        layer.frame = stage.frame(area)
        parent.addSublayer(layer)
        placed.append((layer, area, parent))
        return layer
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
            return [1, 0, 0.9, 0, 0.95]
        }
        return [dark ? 0.15 : 0.55, Float(NeronFace.rest(dark: dark)), 0, dark ? 0.03 : 0.33, 0]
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

    private static let times = [0, 0.02, 0.05, 0.09, 0.13, 0.18, 0.25, 0.33, 0.43, 0.56, 0.72, 0.92, 1.18, 1.5, 2, 2.8, NeronFace.cycle]

    private func play() {
        let now = wall.convertTime(CACurrentMediaTime(), from: nil)
        for pulse in pulses {
            pulse.layer.removeAllAnimations()
            guard let start else {
                pulse.layer.opacity = Float(pulse.value(NeronFace.pulse(NeronFace.age(of: pulse.index, at: 1))))
                continue
            }
            pulse.layer.opacity = 0
            let animation = NeronBoard.track("opacity", Self.times, over: NeronFace.cycle) { pulse.value(NeronFace.pulse($0)) }
            let shift = Double(pulse.index) / Double(NeronFace.sparks.count) - 1
            animation.beginTime = now - Date.now.timeIntervalSince(start) + shift * NeronFace.cycle
            animation.repeatCount = .infinity
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            pulse.layer.add(animation, forKey: "pulse")
        }
    }

    private func fade(to levels: [Float], animated: Bool) {
        for (layer, level) in zip(groups, levels) {
            let from = layer.presentation()?.opacity ?? layer.opacity
            NeronBoard.still { layer.opacity = level }
            guard animated, from != level else {
                layer.removeAnimation(forKey: "fade")
                continue
            }
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = from
            animation.toValue = level
            animation.duration = 0.7
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(animation, forKey: "fade")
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

    static func glint(_ time: Double) -> Double {
        -0.32 + 1.55 * NeronFace.smooth(time, -0.08, 0.95)
    }

    static func shine(_ time: Double) -> Double {
        NeronFace.smooth(time, 0.02, 0.2) * (1 - NeronFace.smooth(time, 0.6, 0.95))
    }

    static func wall(_ index: Int, _ time: Double) -> Double {
        let away = abs(glint(time) + 0.36 - Double(index) * 0.12) / 0.12
        return shine(time) * min(max(1.15 * (1 - away), 0), 1)
    }

    static func cover(_ time: Double) -> Double {
        1 - NeronFace.smooth(time, 0.46, 1)
    }

    static func blur(_ time: Double) -> Double {
        NeronFace.smooth(time, 0.4, 0.85)
    }

    static func ink(_ time: Double, dark: Bool) -> Double {
        let settle = NeronFace.smooth(time, 0.4, 1)
        return NeronFace.smooth(time, 0, 0.24) * (0.95 + (NeronFace.rest(dark: dark) - 0.95) * settle)
    }
}

final class NeronSplashView: NeronLayerHost {
    private let board = NeronBoard()
    private let backdrop = CAGradientLayer()
    private let wall = NeronBoard.group()
    private let face = NeronBoard.group()
    private let shine = CALayer()
    private let cutout = CALayer()
    private var band: CAGradientLayer?
    private var started = false
    private var done: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        let layers = [backdrop, wall, face, shine]
#if os(macOS)
        let top = 1.0
        wantsLayer = true
        layer?.masksToBounds = false
        layers.forEach { layer?.addSublayer($0) }
#else
        let top = 0.0
        isUserInteractionEnabled = false
        layers.forEach { layer.addSublayer($0) }
#endif
        backdrop.startPoint = CGPoint(x: 0.5, y: top)
        backdrop.endPoint = CGPoint(x: 0.5, y: 1 - top)
        shine.mask = cutout
        shine.opacity = 0
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(stage: NeronStage, scale: CGFloat, dark: Bool, colors: [CGColor], done: @escaping () -> Void) {
        self.done = done
        NeronBoard.still {
            backdrop.colors = colors
            backdrop.frame = CGRect(origin: .zero, size: stage.size)
            shine.frame = backdrop.frame
            cutout.frame = backdrop.frame
            board.move(to: stage)
        }
        guard !started, stage.size.width > 1 else { return }
        started = true
        let key = NeronArt.Key(side: stage.side, scale: scale, dark: dark)
        Task { [weak self] in
            let art = await Task.detached(priority: .userInitiated) { NeronArt.splash(key) }.value
            NeronBoard.still { self?.install(art) }
            try? await Task.sleep(for: .milliseconds(30))
            NeronBoard.still { self?.play(dark: dark) }
            try? await Task.sleep(for: .seconds(NeronSplash.total + 0.05))
            self?.done()
        }
    }

    private func install(_ art: NeronArt) {
        for image in art.walls {
            board.add(image, area: NeronFace.lightArea, to: wall).opacity = 0
        }
        let soft = NeronArt.soft(dark: art.key.dark)
        for parent in [face, cutout] {
            board.add(art.sharp, area: NeronFace.box, to: parent).opacity = 0
            board.add(soft, area: NeronFace.lightArea, to: parent).opacity = 0
        }
        let band = CAGradientLayer()
        band.startPoint = CGPoint(x: 0, y: 0.5)
        band.endPoint = CGPoint(x: 1, y: 0.5)
        let embers = (0...32).map { step in
            let offset = (Double(step) / 16 - 1) * Self.reach
            return NeronFace.Ember(heat: 0.9 * exp(-offset * offset), dark: art.key.dark)
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        band.colors = embers.compactMap { CGColor(colorSpace: space, components: [$0.color.x, $0.color.y, $0.color.z, $0.alpha]) }
        shine.addSublayer(band)
        self.band = band
    }

    private static let reach = 2.4
    private static let span = 561.7
    private static let slope = 0.4218

    private func play(dark: Bool) {
        let total = NeronSplash.total
        let times = (0...60).map { Double($0) / 60 * total }
        let begin = backdrop.convertTime(CACurrentMediaTime(), from: nil)
        func run(_ layer: CALayer?, _ keyPath: String = "opacity", _ value: (Double) -> Double) {
            let animation = NeronBoard.track(keyPath, times, over: total, value)
            animation.beginTime = begin
            layer?.add(animation, forKey: keyPath)
        }
        run(backdrop) { NeronSplash.cover($0) }
        for (index, layer) in (wall.sublayers ?? []).enumerated() {
            run(layer) { NeronSplash.wall(index, $0) }
        }
        run(face.sublayers?.first) { NeronSplash.ink($0, dark: dark) * (1 - NeronSplash.blur($0)) }
        run(face.sublayers?.last) { NeronSplash.ink($0, dark: dark) * NeronSplash.blur($0) * NeronSplash.cover($0) }
        run(cutout.sublayers?.first) { 1 - NeronSplash.blur($0) }
        run(cutout.sublayers?.last) { NeronSplash.blur($0) }
        run(shine) { 0.95 * NeronSplash.shine($0) }

        let width = 2 * Self.reach * 0.21 * Self.span
        let middle = stageFrame(CGRect(x: 512 - width / 2, y: 456.2 - 600, width: width, height: 1200))
        band?.bounds = CGRect(origin: .zero, size: middle.size)
        band?.position = CGPoint(x: middle.midX, y: middle.midY)
#if os(macOS)
        band?.setAffineTransform(CGAffineTransform(a: 1, b: 0, c: Self.slope, d: 1, tx: 0, ty: 0))
#else
        band?.setAffineTransform(CGAffineTransform(a: 1, b: 0, c: -Self.slope, d: 1, tx: 0, ty: 0))
#endif
        let travel = Self.span * board.stage.side / NeronFace.box.width
        run(band, "position.x") { middle.midX + travel * (NeronSplash.glint($0) - 0.5) }
    }

    private func stageFrame(_ area: CGRect) -> CGRect {
        board.stage.frame(area)
    }
}

#if os(macOS)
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

struct NeronSplashLayers: NSViewRepresentable {
    var stage: NeronStage
    var done: () -> Void

    func makeNSView(context: Context) -> NeronSplashView {
        NeronSplashView(frame: .zero)
    }

    func updateNSView(_ view: NeronSplashView, context: Context) {
        let environment = context.environment
        let colors = [Palette.backgroundTop, Palette.backgroundBottom].map { $0.resolve(in: environment).cgColor }
        view.update(stage: stage, scale: environment.displayScale, dark: environment.colorScheme == .dark, colors: colors, done: done)
    }
}
#else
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

struct NeronSplashLayers: UIViewRepresentable {
    var stage: NeronStage
    var done: () -> Void

    func makeUIView(context: Context) -> NeronSplashView {
        NeronSplashView(frame: .zero)
    }

    func updateUIView(_ view: NeronSplashView, context: Context) {
        let environment = context.environment
        let colors = [Palette.backgroundTop, Palette.backgroundBottom].map { $0.resolve(in: environment).cgColor }
        view.update(stage: stage, scale: environment.displayScale, dark: environment.colorScheme == .dark, colors: colors, done: done)
    }
}
#endif
