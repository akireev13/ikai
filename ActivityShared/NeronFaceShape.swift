import SwiftUI

enum NeronFace {
    static let box = CGRect(x: 84, y: 77.5, width: 856, height: 856)
    static let count = 28
    static let lightBox = CGRect(x: -38, y: -90, width: 1100, height: 1220)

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

    static let shadows: Path = {
        let center = CGPoint(x: lightBox.midX, y: lightBox.midY)
        let ends = lines.flatMap(tips).map { tip in
            (angle: atan2(tip.y - center.y, tip.x - center.x), reach: hypot(tip.x - center.x, tip.y - center.y))
        }
        .sorted { $0.angle < $1.angle }
        var path = Path()
        for (index, end) in ends.enumerated() {
            let before = index > 0 ? ends[index - 1].angle : ends[ends.count - 1].angle - 2 * .pi
            let after = index + 1 < ends.count ? ends[index + 1].angle : ends[0].angle + 2 * .pi
            let half = min(end.angle - before, after - end.angle, 0.105) * 0.31
            let start = end.reach - 6
            func point(_ angle: CGFloat, _ reach: CGFloat) -> CGPoint {
                CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
            }
            path.addLines([
                point(end.angle, start),
                point(end.angle + half, start * 1.3),
                point(end.angle + half, 900),
                point(end.angle - half, 900),
                point(end.angle - half, start * 1.3),
            ])
            path.closeSubpath()
        }
        return path
    }()

    private static func tips(_ line: Path) -> [CGPoint] {
        var points: [CGPoint] = []
        line.forEach { element in
            switch element {
            case .move(let point), .line(let point):
                points.append(point)
            default:
                break
            }
        }
        guard let left = points.min(by: { $0.x < $1.x }), let right = points.max(by: { $0.x < $1.x }) else { return [] }
        return [left, right]
    }

    static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func light(_ color: Color) -> Gradient {
        falloff(color) { reach in
            0.95 * exp(-pow(reach / 0.59, 2)) * (1 - smooth(reach, 0.55, 1))
        }
    }

    static func lightShadow(_ color: Color) -> Gradient {
        falloff(color) { reach in
            0.8 * (1 - smooth(reach, 0.72, 1))
        }
    }

    private static func falloff(_ color: Color, _ value: (Double) -> Double) -> Gradient {
        Gradient(stops: (0...32).map { step in
            let reach = Double(step) / 32
            return Gradient.Stop(color: color.opacity(value(reach)), location: reach)
        })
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
        dark ? color(0xE9BC62) : color(0xB8862E)
    }

    static func green(dark: Bool) -> Color {
        dark ? color(0x7ED39A) : color(0x3E8E5A)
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

struct NeronCastLight: View {
    var color: Color
    var side: CGFloat

    var body: some View {
        let scale = side / NeronFace.box.width
        let area = NeronFace.lightBox
        ZStack {
            Canvas { context, size in
                Self.center(&context, size)
                context.fill(
                    Path(CGRect(x: -1, y: -1, width: 2, height: 2)),
                    with: .radialGradient(NeronFace.light(color), center: .zero, startRadius: 0, endRadius: 1)
                )
            }
            Canvas { context, size in
                Self.center(&context, size)
                let cast = CGAffineTransform(scaleX: 2 / area.width, y: 2 / area.height)
                    .translatedBy(x: -area.midX, y: -area.midY)
                context.fill(
                    NeronFace.shadows.applying(cast),
                    with: .radialGradient(NeronFace.lightShadow(.black), center: .zero, startRadius: 0, endRadius: 1)
                )
            }
            .blur(radius: 4 * side / 380)
            .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: area.width * scale, height: area.height * scale)
        .position(x: (area.midX - NeronFace.box.minX) * scale, y: (area.midY - NeronFace.box.minY) * scale)
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private static func center(_ context: inout GraphicsContext, _ size: CGSize) {
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.scaleBy(x: size.width / 2, y: size.height / 2)
    }
}
