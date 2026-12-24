import SwiftUI

enum NeronFace {
    static let box = CGRect(x: 84, y: 77.5, width: 856, height: 856)
    static let count = 28
    static let lightArea = CGRect(x: -188, y: -360, width: 1400, height: 1760)

    static let bubbleBody = Path(roundedRect: CGRect(x: 690, y: 560, width: 250, height: 130), cornerRadius: 65)

    static let bubbleTail = Path { path in
        path.move(to: CGPoint(x: 730, y: 682))
        path.addLine(to: CGPoint(x: 684, y: 722))
        path.addLine(to: CGPoint(x: 772, y: 678))
        path.closeSubpath()
    }

    static let bubbleDots = Path { path in
        for index in 0..<3 {
            path.addEllipse(in: CGRect(x: 734 + CGFloat(index) * 62, y: 606, width: 38, height: 38))
        }
    }

    static let bubbleCheck = Path { path in
        path.move(to: CGPoint(x: 770, y: 627))
        path.addLine(to: CGPoint(x: 803, y: 657))
        path.addLine(to: CGPoint(x: 862, y: 595))
    }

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

    static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    static let cycle = 4.2

    static let sparks: [Spark] = [
        Spark(row: 16, spot: 0.3), Spark(row: 7, spot: 0.6), Spark(row: 22, spot: 0.5), Spark(row: 12, spot: 0.8),
        Spark(row: 4, spot: 0.4), Spark(row: 19, spot: 0.2), Spark(row: 10, spot: 0.7), Spark(row: 24, spot: 0.5),
        Spark(row: 14, spot: 0.5), Spark(row: 2, spot: 0.5), Spark(row: 20, spot: 0.8), Spark(row: 8, spot: 0.25),
        Spark(row: 17, spot: 0.6), Spark(row: 5, spot: 0.7),
    ]

    struct Spark {
        static let peak = 0.96

        var row: Int
        var spot: Double

        func heat(row: Int, along: Double) -> Double {
            let across = Double(row - self.row) / 0.6
            let aside = (along - spot) / 0.55
            return Self.peak * exp(-across * across - aside * aside)
        }
    }

    static func pulse(_ age: Double) -> Double {
        (1 - exp(-age / 0.1)) * exp(-max(age - 0.18, 0) / 0.42) / 0.8345
    }

    static func age(of index: Int, at time: Double) -> Double {
        let phase = time / cycle - Double(index) / Double(sparks.count)
        return (phase - phase.rounded(.down)) * cycle
    }

    struct Ember {
        var color: SIMD3<Double>
        var alpha: Double

        init(heat: Double, dark: Bool) {
            let glow = 1 - exp(-2.6 * heat)
            alpha = NeronFace.smooth(glow, 0, dark ? 0.35 : 0.38)
            color = NeronFace.mix(dark ? Self.dark : Self.light, glow)
            if !dark {
                color += (SIMD3(0.88, 0.74, 0.48) - color) * 0.45 * NeronFace.smooth(glow, 0.55, 1)
            }
        }

        private static let dark: [(Double, SIMD3<Double>)] = [
            (0, SIMD3(0.984, 0.973, 0.945)), (0.45, SIMD3(1, 0.9, 0.67)), (0.78, SIMD3(1, 0.94, 0.77)), (1, SIMD3(1, 0.985, 0.91)),
        ]
        private static let light: [(Double, SIMD3<Double>)] = [
            (0, SIMD3(0.5, 0.36, 0.17)), (0.35, SIMD3(0.65, 0.48, 0.24)), (0.7, SIMD3(0.74, 0.56, 0.3)), (1, SIMD3(0.8, 0.63, 0.36)),
        ]
    }

    static func mix(_ stops: [(Double, SIMD3<Double>)], _ value: Double) -> SIMD3<Double> {
        guard let first = stops.first, let last = stops.last else { return .zero }
        if value <= first.0 { return first.1 }
        for (low, high) in zip(stops, stops.dropFirst()) where value <= high.0 {
            return low.1 + (high.1 - low.1) * ((value - low.0) / (high.0 - low.0))
        }
        return last.1
    }

    static func embers(_ context: inout GraphicsContext, dark: Bool) {
        let levels = sparks.indices.map { pulse(age(of: $0, at: 1)) }
        for (row, line) in lines.enumerated() {
            let stops = (0...12).map { step in
                let along = Double(step) / 12
                let heat = zip(sparks, levels).reduce(0.0) { $0 + $1.0.heat(row: row, along: along) * $1.1 }
                let ember = Ember(heat: heat, dark: dark)
                let color = Color(.sRGB, red: ember.color.x, green: ember.color.y, blue: ember.color.z, opacity: ember.alpha)
                return Gradient.Stop(color: color, location: along)
            }
            let bounds = line.boundingRect
            context.fill(line, with: .linearGradient(
                Gradient(stops: stops),
                startPoint: CGPoint(x: bounds.minX, y: 0),
                endPoint: CGPoint(x: bounds.maxX, y: 0)
            ))
        }
    }

    static func bubble(_ context: inout GraphicsContext, color: Color) {
        context.fill(bubbleBody, with: .color(color))
        context.fill(bubbleTail, with: .color(color))
    }

    static let bubbleDotColor = color(0x1A1612)

    static func bubbleMark(_ context: inout GraphicsContext, check: Bool) {
        if check {
            context.stroke(bubbleCheck, with: .color(bubbleDotColor), style: StrokeStyle(lineWidth: 26, lineCap: .round, lineJoin: .round))
        } else {
            context.fill(bubbleDots, with: .color(bubbleDotColor))
        }
    }

    static func gold(dark: Bool) -> Color {
        dark ? color(0xE9BC62) : color(0xA98142)
    }

    static func green(dark: Bool) -> Color {
        dark ? color(0x7ED39A) : color(0x4E8465)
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
            Gradient(colors: [color(0xA9A5A0), color(0x5B5753)]),
            startPoint: CGPoint(x: 0, y: 103),
            endPoint: CGPoint(x: 0, y: 908)
        )
    }
}

struct NeronGlow: View {
    var dark: Bool
    var side: CGFloat

    var body: some View {
        let scale = side / NeronFace.box.width
        let area = NeronFace.lightArea
        Image(dark ? "neron-glow-dark" : "neron-glow-light")
            .resizable()
            .interpolation(.high)
            .frame(width: area.width * scale, height: area.height * scale)
            .position(x: (area.midX - NeronFace.box.minX) * scale, y: (area.midY - NeronFace.box.minY) * scale)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
