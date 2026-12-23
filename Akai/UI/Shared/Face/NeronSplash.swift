import SwiftUI

enum NeronSplash {
    static let total = 1.7
    static let moments = [0.06, 0.12, 0.18, 0.24, 0.3, 0.37, 0.45, 0.54, 0.66, 0.82, 1.02, 1.28]
    static let rise = 0.4
    static let thin = 0.1
    private static var shown = false

    static func claim() -> Bool {
        guard !shown else { return false }
        shown = true
        return true
    }

    static func cover(_ time: Double) -> Double {
        1 - NeronFace.smooth(time, 0.5, 1)
    }

    static func wall(_ time: Double) -> Double {
        let last = moments[moments.count - 1]
        let ending = (total - time) / (total - last)
        return min(time / moments[0], 1) * min(max(ending, 0), 1)
    }

    static func sharp(_ time: Double) -> Double {
        (1 - settle(time)) * (1 - melt(time))
    }

    static func soft(_ time: Double) -> Double {
        0.95 * (1 - settle(time)) * melt(time)
    }

    static func eyes(_ time: Double, dark: Bool) -> Double {
        let glow = 1 - exp(-2.86 * fading(time))
        let warmth = min(1.4 * glow, 0.85)
        let rest = settle(time) * (NeronFace.rest(dark: dark) + 0.35 * warmth)
        return warmth * (soft(time) + rest) * (1 - NeronFace.smooth(time, 1.3, total))
    }

    private static func settle(_ time: Double) -> Double {
        NeronFace.smooth(time, 0.7, 1.2)
    }

    private static func melt(_ time: Double) -> Double {
        NeronFace.smooth(time, 0.8, 1.15)
    }

    private static func fading(_ time: Double) -> Double {
        exp(-max(time - 0.42, 0) / 0.36)
    }

    struct Row {
        var away: Double
        var isEye: Bool
        var start: Double

        init(_ index: Int) {
            away = Double(index) - 12.6
            let distance = max(abs(away) - 0.7, 0)
            isEye = distance == 0
            start = 0.15 + 0.017 * distance
        }

        var times: [Double] {
            var times: [Double] = [0]
            if abs(away) < 2 {
                for step in 1...36 {
                    times.append(Double(step) * 0.025)
                }
                times.append(contentsOf: [1, 1.1, 1.2])
            } else {
                for step in 0...14 {
                    times.append(start + Double(step) * 0.46 / 14)
                }
            }
            times.append(NeronSplash.total)
            return times
        }

        var stops: Int {
            isEye ? 33 : 9
        }

        func heat(_ time: Double, across: Double) -> Double {
            let nearness = away / 1.15
            let eye = exp(-nearness * nearness) * NeronFace.smooth(time, 0, 0.16) * NeronSplash.fading(time)
            guard !isEye else { return eye * 1.1 }
            let born = NeronFace.smooth(time, start, start + 0.1) * (1 - NeronFace.smooth(time, start + 0.12, start + 0.46))
            let aside = across / 0.6
            let spread = 0.5 + 0.5 * exp(-aside * aside)
            let ember = born * 0.42 * spread
            return min(ember + eye * 1.1, 1.1)
        }

        func opacity(_ time: Double, across: Double) -> Double {
            guard isEye else { return 0.95 * NeronFace.smooth(time, start, start + 0.2) }
            let left = 1 - min(max(time / 0.3, 0), 1)
            let reach = 1.32 * (1 - pow(left, 2.2))
            return 0.95 * NeronFace.smooth(reach - abs(across), 0, 0.3)
        }
    }
}

struct NeronSplashArt: @unchecked Sendable {
    struct Thread {
        var area: CGRect
        var full: CGPath
        var thin: CGPath?
        var start: Double
        var times: [Double]
        var colors: [[CGColor]]
    }

    var walls: [CGImage]
    var soft: CGImage?
    var eyes: CGImage?
    var threads: [Thread]

    static func make(side: CGFloat, dark: Bool) -> NeronSplashArt {
        NeronSplashArt(
            walls: NeronArt.splash(dark: dark),
            soft: NeronArt.soft(dark: dark),
            eyes: NeronArt.eyes(dark: dark),
            threads: NeronFace.lines.indices.map { thread($0, scale: side / NeronFace.box.width, dark: dark) }
        )
    }

    private static func thread(_ index: Int, scale: CGFloat, dark: Bool) -> Thread {
        let row = NeronSplash.Row(index)
        let points = corners(of: NeronFace.lines[index])
        let area = NeronFace.lines[index].boundingRect.insetBy(dx: -2, dy: -2)
        let ink = NeronArt.ink(at: area.midY, dark: dark)
        let times = row.times
        let colors = times.map { time -> [CGColor] in
            (0..<row.stops).compactMap { step -> CGColor? in
                let across = Double(step) / Double(row.stops - 1) * 2 - 1
                let ember = NeronFace.Ember(heat: row.heat(time, across: across), dark: dark)
                let color: SIMD3<Double> = ink + (ember.color - ink) * ember.alpha
                let opacity = row.opacity(time, across: across)
                return CGColor(colorSpace: NeronArt.space, components: [color.x, color.y, color.z, opacity])
            }
        }
        return Thread(
            area: area,
            full: outline(points, in: area, scale: scale),
            thin: row.isEye ? nil : outline(thinned(points), in: area, scale: scale),
            start: row.start,
            times: times,
            colors: colors
        )
    }

    private static func corners(of path: Path) -> [CGPoint] {
        var points: [CGPoint] = []
        path.forEach { element in
            switch element {
            case .move(let point), .line(let point):
                points.append(point)
            default:
                break
            }
        }
        return points
    }

    private static func thinned(_ points: [CGPoint]) -> [CGPoint] {
        var bins: [Int: ClosedRange<CGFloat>] = [:]
        for point in points {
            let bin = Int((point.x / 5).rounded())
            let range = bins[bin] ?? point.y...point.y
            bins[bin] = min(range.lowerBound, point.y)...max(range.upperBound, point.y)
        }
        let middle = bins.keys.sorted().map { bin -> CGPoint in
            let range = bins[bin] ?? 0...0
            return CGPoint(x: CGFloat(bin) * 5, y: (range.lowerBound + range.upperBound) / 2)
        }
        guard let first = middle.first, let last = middle.last else { return points }
        return points.map { point -> CGPoint in
            var center = point.x <= first.x ? first.y : last.y
            if point.x > first.x, point.x < last.x, let next = middle.firstIndex(where: { $0.x >= point.x }) {
                let low = middle[next - 1]
                let high = middle[next]
                let share = (point.x - low.x) / (high.x - low.x)
                center = low.y + (high.y - low.y) * share
            }
            return CGPoint(x: point.x, y: center + (point.y - center) * NeronSplash.thin)
        }
    }

    private static func outline(_ points: [CGPoint], in area: CGRect, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { point -> CGPoint in
#if os(macOS)
            return CGPoint(x: (point.x - area.minX) * scale, y: (area.maxY - point.y) * scale)
#else
            return CGPoint(x: (point.x - area.minX) * scale, y: (point.y - area.minY) * scale)
#endif
        })
        path.closeSubpath()
        return path
    }
}

final class NeronSplashView: NeronLayerHost {
    private let board = NeronBoard()
    private let backdrop = CAGradientLayer()
    private let wall = NeronBoard.group()
    private let threads = NeronBoard.group()
    private let soft = NeronBoard.group()
    private let eyes = NeronBoard.group()
    private var look: Look?
    private var begin: Double?
    private var running: Task<Void, Never>?

    private struct Look: Equatable {
        var side: CGFloat
        var dark: Bool
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let layers = [backdrop, wall, threads, soft, eyes]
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
        [wall, threads, soft, eyes].forEach { $0.opacity = 0 }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(stage: NeronStage, scale: CGFloat, dark: Bool, colors: [CGColor], done: @escaping () -> Void) {
        NeronBoard.still {
            backdrop.colors = colors
            backdrop.frame = CGRect(origin: .zero, size: stage.size)
            board.move(to: stage)
        }
        let look = Look(side: stage.side, dark: dark)
        guard stage.size.width > 1, look != self.look else { return }
        self.look = look
        running?.cancel()
        running = Task { [weak self] in
            let art = await Task.detached(priority: .userInitiated) { NeronSplashArt.make(side: look.side, dark: dark) }.value
            await self?.appear()
            guard !Task.isCancelled else { return }
            NeronBoard.still { self?.install(art, scale: scale, dark: dark) }
            try? await Task.sleep(for: .seconds(NeronSplash.total + 0.1))
            guard !Task.isCancelled else { return }
            done()
        }
    }

    private func appear() async {
#if os(macOS)
        for _ in 0..<60 where window?.occlusionState.contains(.visible) != true {
            try? await Task.sleep(for: .milliseconds(30))
        }
#endif
    }

    private func install(_ art: NeronSplashArt, scale: CGFloat, dark: Bool) {
        let begin = self.begin ?? backdrop.convertTime(CACurrentMediaTime(), from: nil) + 0.03
        self.begin = begin
        for group in [wall, threads, soft, eyes] {
            board.clear(group)
        }
        let light = board.add(art.walls.first, area: NeronFace.lightArea, to: wall)
        light.add(keys("contents", NeronSplash.moments, art.walls, begin), forKey: "contents")
        _ = board.add(art.soft, area: NeronFace.lightArea, to: soft)
        _ = board.add(art.eyes, area: NeronFace.lightArea, to: eyes)
        let kind = UserDefaults.standard.string(forKey: "AkaiSplashKind") ?? "a"
        if kind == "b" {
            plain(art, scale: scale, begin: begin)
        }
        for thread in art.threads where kind != "b" {
            let strip = CAGradientLayer()
            strip.startPoint = CGPoint(x: 0, y: 0.5)
            strip.endPoint = CGPoint(x: 1, y: 0.5)
            strip.contentsScale = scale
            strip.colors = thread.colors.last
            board.place(strip, area: thread.area, in: threads)
            if kind == "a" {
                strip.add(keys("colors", thread.times, thread.colors, begin), forKey: "colors")
            }
            let shape = CAShapeLayer()
            shape.frame = strip.bounds
            shape.contentsScale = scale
            shape.path = thread.full
            strip.mask = shape
            guard let thin = thread.thin else { continue }
            let growth = CABasicAnimation(keyPath: "path")
            growth.fromValue = thin
            growth.toValue = thread.full
            growth.beginTime = begin + thread.start
            growth.duration = NeronSplash.rise
            growth.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 0.53, 0.41, 0.97)
            growth.isRemovedOnCompletion = false
            growth.fillMode = .both
            shape.add(growth, forKey: "path")
        }
        run(backdrop, begin) { NeronSplash.cover($0) }
        run(wall, begin) { NeronSplash.wall($0) }
        run(threads, begin) { NeronSplash.sharp($0) }
        run(soft, begin) { NeronSplash.soft($0) }
        run(eyes, begin) { NeronSplash.eyes($0, dark: dark) }
    }

    private func plain(_ art: NeronSplashArt, scale: CGFloat, begin: Double) {
        for thread in art.threads {
            let shape = CAShapeLayer()
            shape.contentsScale = scale
            shape.path = thread.full
            let middle = thread.colors.map { $0[$0.count / 2] }
            shape.fillColor = middle.last
            board.place(shape, area: thread.area, in: threads)
            shape.add(keys("fillColor", thread.times, middle, begin), forKey: "fillColor")
            guard let thin = thread.thin else {
                let reveal = CAGradientLayer()
                reveal.startPoint = CGPoint(x: 0, y: 0.5)
                reveal.endPoint = CGPoint(x: 1, y: 0.5)
                reveal.colors = [0, 1, 1, 0].map { CGColor(gray: 0, alpha: $0) }
                reveal.locations = [0, 0.12, 0.88, 1]
                reveal.frame = CGRect(x: -shape.bounds.width * 0.16, y: 0, width: shape.bounds.width * 1.32, height: shape.bounds.height)
                shape.mask = reveal
                let times = (0...20).map { Double($0) * 0.015 }
                reveal.add(keys("transform.scale.x", times, times.map { max(1 - pow(1 - $0 / 0.3, 2.2), 0.001) }, begin), forKey: "reveal")
                continue
            }
            let growth = CABasicAnimation(keyPath: "path")
            growth.fromValue = thin
            growth.toValue = thread.full
            growth.beginTime = begin + thread.start
            growth.duration = NeronSplash.rise
            growth.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 0.53, 0.41, 0.97)
            growth.isRemovedOnCompletion = false
            growth.fillMode = .both
            shape.add(growth, forKey: "path")
        }
    }

    private func run(_ layer: CALayer, _ begin: Double, _ value: (Double) -> Double) {
        let total = NeronSplash.total
        let animation = NeronBoard.track("opacity", (0...85).map { Double($0) / 85 * total }, over: total, value)
        animation.beginTime = begin
        layer.add(animation, forKey: "opacity")
    }

    private func keys(_ keyPath: String, _ times: [Double], _ values: [Any], _ begin: Double) -> CAKeyframeAnimation {
        let first = times.first ?? 0
        let span = max((times.last ?? 0) - first, 0.01)
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: min(($0 - first) / span, 1)) }
        animation.duration = span
        animation.beginTime = begin + first
        animation.calculationMode = .linear
        animation.isRemovedOnCompletion = false
        animation.fillMode = .both
        return animation
    }
}

#if os(macOS)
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
