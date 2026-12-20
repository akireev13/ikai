import SwiftUI

enum NeronFace {
    static let box = CGRect(x: 84, y: 77.5, width: 856, height: 856)
    static let eyes = [CGPoint(x: 377, y: 412.5), CGPoint(x: 647, y: 412.5)]
    static let eyeLines = 11...14
    static let count = 28

    static let lines: [Path] = {
        guard let data = Data(base64Encoded: NeronFaceData.encoded, options: .ignoreUnknownCharacters) else { return [] }
        var paths: [Path] = []
        data.withUnsafeBytes { raw in
            var offset = 0
            func next() -> CGFloat? {
                guard offset + 2 <= raw.count else { return nil }
                let value = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                offset += 2
                return CGFloat(value)
            }
            while let count = next() {
                var path = Path()
                for index in 0..<Int(count) {
                    guard let x = next(), let y = next() else { break }
                    let point = CGPoint(x: x / 10, y: y / 10)
                    if index == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                path.closeSubpath()
                paths.append(path)
            }
        }
        return paths
    }()

    static func side(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.86, 380), 1)
    }

    static func rest(dark: Bool) -> Double {
        dark ? 0.16 : 0.18
    }

    static func gold(dark: Bool) -> Color {
        dark ? color(0xE9BC62) : color(0xB8862E)
    }

    static func color(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    static func ink(dark: Bool) -> GraphicsContext.Shading {
        if dark {
            return .color(color(0xFBF8F1))
        }
        return .linearGradient(
            Gradient(colors: [color(0x3B3229), color(0x070605)]),
            startPoint: CGPoint(x: 0, y: 103),
            endPoint: CGPoint(x: 0, y: 908)
        )
    }
}

enum NeronMotion {
    static let frozen: Double? = UserDefaults.standard.string(forKey: "AkaiWaveAt").flatMap(Double.init)
    static let period = 2.3
    static let step = 0.058
    static let pulseDelay = 0.662

    static func line(_ index: Int, at time: Double) -> Double {
        keyframe(time - Double(index) * step, rise: 0.11, fall: 0.3)
    }

    static func lines(at time: Double) -> [Double] {
        (0..<NeronFace.count).map { line($0, at: time) }
    }

    static func pulse(at time: Double) -> Double {
        keyframe(time - pulseDelay, rise: 0.15, fall: 0.42)
    }

    static func keyframe(_ local: Double, rise: Double, fall: Double) -> Double {
        guard local >= 0 else { return 0 }
        let phase = local.truncatingRemainder(dividingBy: period) / period
        if phase < rise {
            return ease(phase / rise)
        }
        if phase < fall {
            return 1 - ease((phase - rise) / (fall - rise))
        }
        return 0
    }

    static func ease(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        var s = x
        for _ in 0..<8 {
            let inverse = 1 - s
            let value = 3 * inverse * inverse * s * 0.42 + 3 * inverse * s * s * 0.58 + s * s * s - x
            let slope = 3 * inverse * inverse * 0.42 + 6 * inverse * s * (0.58 - 0.42) + 3 * s * s * (1 - 0.58)
            guard abs(slope) > 1e-6 else { break }
            s = min(max(s - value / slope, 0), 1)
        }
        let inverse = 1 - s
        return 3 * inverse * s * s + s * s * s
    }

    static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func bump(_ t: Double, _ a: Double, _ peak: Double, _ b: Double) -> Double {
        t < peak ? smooth(t, a, peak) : 1 - smooth(t, peak, b)
    }
}

struct FaceCanvas: View {
    enum Layer {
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

struct NeronBackdrop: View {
    var start: Date?
    var thinking: Bool
    var free: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { proxy in
            ZStack {
                ScreenBackground()
                FaceSquare(size: proxy.size) { _, unit in
                    FaceCanvas(layer: .lines(nil), dark: dark)
                        .blur(radius: 7 * unit)
                        .opacity(NeronFace.rest(dark: dark))
                }
                if let start {
                    FaceSquare(size: proxy.size) { _, unit in
                        ZStack {
                            if free {
                                ThinkingWave(start: start, dark: dark)
                                    .blur(radius: 1.4 * unit)
                                    .opacity(thinking ? (dark ? 0.44 : 0.36) : 0)
                                    .transition(.opacity)
                            } else {
                                ThinkingWave(start: start, dark: dark)
                                    .blur(radius: 7 * unit)
                                    .opacity(thinking ? (dark ? 0.36 : 0.3) : 0)
                                    .transition(.opacity)
                            }
                            ThinkingEyes(start: start, layer: .halo, strength: 0.6, dark: dark)
                                .blur(radius: 22 * unit)
                                .opacity(thinking ? 1 : 0)
                            if free {
                                ThinkingEyes(start: start, layer: .eyeLines, strength: 0.8, dark: dark)
                                    .blur(radius: 1.4 * unit)
                                    .opacity(thinking ? 1 : 0)
                                    .transition(.opacity)
                            }
                        }
                        .animation(.easeInOut(duration: 0.9), value: thinking)
                        .animation(.easeInOut(duration: 0.9), value: free)
                    }
                    .transition(.identity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ThinkingWave: View {
    var start: Date
    var dark: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            FaceCanvas(layer: .lines(NeronMotion.lines(at: (NeronMotion.frozen ?? timeline.date.timeIntervalSince(start)))), dark: dark)
        }
    }
}

private struct ThinkingEyes: View {
    var start: Date
    var layer: FaceCanvas.Layer
    var strength: Double
    var dark: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            FaceCanvas(layer: layer, paint: .gold, dark: dark)
                .opacity(strength * NeronMotion.pulse(at: (NeronMotion.frozen ?? timeline.date.timeIntervalSince(start))))
        }
    }
}

struct NeronFrame: View {
    var start: Date?
    var thinking: Bool
    var still: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let color = dark ? NeronFace.color(0xE9BC62, 0.55) : NeronFace.color(0xB8862E, 0.42)
        ZStack {
            if still {
                FrameGlow(color: color)
                    .opacity(0.5)
            } else if let start {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    FrameGlow(color: color)
                        .opacity(NeronMotion.pulse(at: (NeronMotion.frozen ?? timeline.date.timeIntervalSince(start))))
                }
            }
        }
        .opacity(thinking ? 1 : 0)
        .animation(.easeInOut(duration: 0.9), value: thinking)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FrameGlow: View {
    var color: Color

    var body: some View {
        Rectangle()
            .strokeBorder(color, lineWidth: 63)
            .padding(-60)
            .blur(radius: 17)
            .clipped()
            .drawingGroup()
    }
}

struct NeronBackdropHost: ViewModifier {
    var thinking: Bool
    var free: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var settle: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .background {
                NeronBackdrop(start: reduceMotion ? nil : start, thinking: thinking, free: free)
                    .ignoresSafeArea()
            }
            .overlay {
                NeronFrame(start: start, thinking: thinking, still: reduceMotion)
                    .ignoresSafeArea()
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
        TimelineView(.animation) { timeline in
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
                            if skipped == nil {
                                skipped = Date.now.timeIntervalSince(start)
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
    }
}
