import SwiftUI

enum NeronFace {
    static let box = CGRect(x: 84, y: 77.5, width: 856, height: 856)
    static let count = 28
    static let lightCenter = CGPoint(x: 512, y: 520)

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

    static let silhouette: Path = {
        let boxes = lines.map(\.boundingRect)
        guard let first = boxes.first, let last = boxes.last else { return Path() }
        var path = Path()
        path.move(to: CGPoint(x: first.midX, y: first.minY))
        for box in boxes {
            path.addLine(to: CGPoint(x: box.minX, y: box.midY))
        }
        path.addLine(to: CGPoint(x: last.midX, y: last.maxY))
        for box in boxes.reversed() {
            path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        }
        path.closeSubpath()
        return path
    }()

    static let rowCenters = lines.map(\.boundingRect.midY)

    static func band(_ rows: Range<Int>) -> CGRect {
        guard !rows.isEmpty, rows.lowerBound >= 0, rows.upperBound <= rowCenters.count else { return .zero }
        let top = rows.lowerBound == 0 ? box.minY : (rowCenters[rows.lowerBound - 1] + rowCenters[rows.lowerBound]) / 2
        let bottom = rows.upperBound == rowCenters.count ? box.maxY : (rowCenters[rows.upperBound - 1] + rowCenters[rows.upperBound]) / 2
        return CGRect(x: box.minX, y: top, width: box.width, height: bottom - top)
    }

    static func lightBounds(_ rows: Range<Int>) -> CGRect {
        let area = band(rows)
        let near = lines[max(rows.lowerBound - 1, 0)..<min(rows.upperBound + 1, lines.count)]
        let reach = near.map(\.boundingRect).reduce(CGRect.null) { $0.union($1) }
        let lit = CGRect(x: reach.minX, y: area.minY, width: reach.width, height: area.height)
        let spread = CGAffineTransform(translationX: lightCenter.x, y: lightCenter.y)
            .scaledBy(x: 1.5, y: 1.5)
            .translatedBy(x: -lightCenter.x, y: -lightCenter.y)
        return lit.union(lit.applying(spread))
    }

    static func slits(_ context: inout GraphicsContext, rows: Range<Int>, color: Color, fade: Bool) {
        context.drawLayer { layer in
            layer.clip(to: silhouette)
            layer.clip(to: Path(band(rows)))
            var light = layer
            light.translateBy(x: lightCenter.x, y: 540)
            light.scaleBy(x: 1, y: 430.0 / 360.0)
            light.fill(
                Path(CGRect(x: -600, y: -600, width: 1200, height: 1200)),
                with: .radialGradient(
                    Gradient(stops: fade ? [
                        .init(color: color.opacity(0.95), location: 0),
                        .init(color: color.opacity(0.81), location: 0.3),
                        .init(color: color.opacity(0.51), location: 0.5),
                        .init(color: color.opacity(0.17), location: 0.7),
                        .init(color: color.opacity(0), location: 1),
                    ] : [
                        .init(color: color.opacity(0.95), location: 0),
                        .init(color: color.opacity(0.81), location: 0.3),
                        .init(color: color.opacity(0.56), location: 0.5),
                        .init(color: color.opacity(0.31), location: 0.7),
                        .init(color: color.opacity(0.11), location: 1),
                    ]),
                    center: .zero,
                    startRadius: 0,
                    endRadius: 360
                )
            )
            layer.blendMode = .destinationOut
            for line in lines {
                layer.fill(line, with: .color(.black))
            }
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
    var rows: Range<Int> = 0..<NeronFace.count
    var color: Color
    var unit: CGFloat

    var body: some View {
        let anchor = UnitPoint(
            x: (NeronFace.lightCenter.x - NeronFace.box.minX) / NeronFace.box.width,
            y: (NeronFace.lightCenter.y - NeronFace.box.minY) / NeronFace.box.height
        )
        ZStack {
            ForEach(1...8, id: \.self) { step in
                slits(fade: true)
                    .scaleEffect(1 + 0.5 * CGFloat(step) / 8, anchor: anchor)
                    .blur(radius: 3 * unit)
                    .opacity(0.16)
            }
            slits(fade: true)
                .scaleEffect(1.5, anchor: anchor)
                .blur(radius: 2.5 * unit)
                .opacity(0.7)
            slits(fade: false)
                .blur(radius: 0.8 * unit)
                .opacity(0.75)
        }
        .accessibilityHidden(true)
    }

    private func slits(fade: Bool) -> some View {
        Canvas { context, size in
            let scale = size.width / NeronFace.box.width
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
            NeronFace.slits(&context, rows: rows, color: color, fade: fade)
        }
    }
}
