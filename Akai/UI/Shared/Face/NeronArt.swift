import ImageIO
import SwiftUI

struct NeronArt: @unchecked Sendable {
    struct Key: Equatable, Sendable {
        var side: CGFloat
        var scale: CGFloat
        var dark: Bool

        var density: CGFloat {
            max(side * scale / NeronFace.box.width, 0.1)
        }
    }

    struct Strip {
        var area: CGRect
        var image: CGImage
    }

    struct Ribbon {
        var hot: Strip
        var warm: Strip
    }

    var key: Key
    var sharp: CGImage?
    var walls: [CGImage]
    var ribbons: [Ribbon]
    var haze: [CGImage]

    static let low = 0.35
    static let ember = 0.2
    private static let row = 440
    static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func thinking(_ key: Key) -> NeronArt {
        NeronArt(
            key: key,
            sharp: sharp(key),
            walls: walls("neron-thinking", dark: key.dark, shade: SIMD3(139, 134, 129) / 255),
            ribbons: NeronFace.sparks.compactMap { spark in
                guard let hot = strip(spark, level: 1, key), let warm = strip(spark, level: ember, key) else { return nil }
                return Ribbon(hot: hot, warm: warm)
            },
            haze: haze(dark: key.dark)
        )
    }

    static func splash(dark: Bool) -> [CGImage] {
        walls("neron-splash", dark: dark, shade: SIMD3(0.86, 0.7, 0.42))
    }

    static func eyes(dark: Bool) -> CGImage? {
        let color: SIMD3<Double> = dark ? SIMD3(1, 0.86, 0.55) : SIMD3(0.74, 0.57, 0.3)
        let palette = (0...255).map { pack(color, Double($0) / 255) }
        return tiles("neron-splash-eyes") { _ in palette }.first
    }

    static func soft(dark: Bool) -> CGImage? {
        tiles("neron-face-soft") { line in
            let height = Double(NeronFace.lightArea.minY) + (Double(line) + 0.5) * Double(NeronFace.lightArea.height) / Double(row)
            let color = ink(at: height, dark: dark)
            return (0...255).map { pack(color, Double($0) / 255) }
        }
        .first
    }

    static func edge(dark: Bool) -> CGImage? {
        let side = 96
        guard let context = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let color: SIMD3<Double> = dark ? SIMD3(232, 165, 80) / 255 : SIMD3(169, 129, 66) / 255
        let rest = exp(-3.2)
        let stops = (0...16).map { step in
            let away = Double(step) / 16
            return (away, color, (exp(-3.2 * away * away) - rest) / (1 - rest))
        }
        guard let gradient = shade(stops) else { return nil }
        let middle = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: CGFloat(side) / 2, options: [])
        return context.makeImage()
    }

    private static func walls(_ name: String, dark: Bool, shade: SIMD3<Double>) -> [CGImage] {
        let palette: [UInt32]
        if dark {
            let glow: [(Double, SIMD3<Double>)] = [
                (0, .zero), (0.12, SIMD3(0.105, 0.058, 0.024)), (0.35, SIMD3(0.4, 0.235, 0.095)),
                (0.65, SIMD3(0.8, 0.545, 0.24)), (1, SIMD3(1, 0.9, 0.7)),
            ]
            palette = (0...255).map { step in
                let color = NeronFace.mix(glow, Double(step) / 255)
                let alpha = color.max()
                return alpha > 0 ? pack(color / alpha, alpha) : 0
            }
        } else {
            palette = (0...255).map { pack(shade, Double($0) / 255) }
        }
        return tiles(dark ? "\(name)-dark" : "\(name)-light") { _ in palette }
    }

    private static func haze(dark: Bool) -> [CGImage] {
        let color = NeronFace.Ember(heat: 0.6, dark: dark).color
        let palette = (0...255).map { pack(color, Double($0) / 255) }
        return tiles("neron-ribbons-soft") { _ in palette }
    }

    static func ink(at height: Double, dark: Bool) -> SIMD3<Double> {
        guard !dark else { return SIMD3(251, 248, 241) / 255 }
        return NeronFace.mix([(103, SIMD3(169, 165, 160) / 255), (908, SIMD3(91, 87, 83) / 255)], height)
    }

    private static func pack(_ color: SIMD3<Double>, _ alpha: Double) -> UInt32 {
        func byte(_ value: Double) -> UInt32 {
            UInt32((min(max(value, 0), 1) * 255).rounded())
        }
        return byte(color.x * alpha) | byte(color.y * alpha) << 8 | byte(color.z * alpha) << 16 | byte(alpha) << 24
    }

    private static func tiles(_ name: String, palette: (Int) -> [UInt32]) -> [CGImage] {
        guard let asset = NSDataAsset(name: name),
              let source = CGImageSourceCreateWithData(asset.data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerPixel == 8,
              let bytes = image.dataProvider?.data as Data?
        else { return [] }
        let width = image.width
        return (0..<image.height / row).compactMap { index in
            var pixels = [UInt32](repeating: 0, count: width * row)
            bytes.withUnsafeBytes { raw in
                pixels.withUnsafeMutableBufferPointer { target in
                    for line in 0..<row {
                        let from = (index * row + line) * image.bytesPerRow
                        let to = line * width
                        palette(line).withUnsafeBufferPointer { colors in
                            for column in 0..<width {
                                target[to + column] = colors[Int(raw[from + column])]
                            }
                        }
                    }
                }
            }
            return picture(pixels.withUnsafeBytes { Data($0) }, width: width, height: row)
        }
    }

    private static func picture(_ data: Data, width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func draw(_ area: CGRect, _ density: CGFloat, _ body: (CGContext) -> Void) -> Strip? {
        let pixels = area.offsetBy(dx: -NeronFace.box.minX, dy: -NeronFace.box.minY)
            .applying(CGAffineTransform(scaleX: density, y: density))
            .integral
        guard pixels.width >= 1, pixels.height >= 1,
              let context = CGContext(
                data: nil,
                width: Int(pixels.width),
                height: Int(pixels.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.translateBy(x: 0, y: pixels.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -pixels.minX, y: -pixels.minY)
        context.scaleBy(x: density, y: density)
        context.translateBy(x: -NeronFace.box.minX, y: -NeronFace.box.minY)
        body(context)
        return context.makeImage().map { image in
            let units = pixels.applying(CGAffineTransform(scaleX: 1 / density, y: 1 / density))
                .offsetBy(dx: NeronFace.box.minX, dy: NeronFace.box.minY)
            return Strip(area: units, image: image)
        }
    }

    private static func shade(_ stops: [(Double, SIMD3<Double>, Double)]) -> CGGradient? {
        let colors = stops.compactMap { stop in
            CGColor(colorSpace: space, components: [stop.1.x, stop.1.y, stop.1.z, stop.2])
        }
        return CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops.map { CGFloat($0.0) })
    }

    private static func sharp(_ key: Key) -> CGImage? {
        draw(NeronFace.box, key.density) { context in
            NeronFace.lines.forEach { context.addPath($0.cgPath) }
            context.clip()
            let stops = [103.0, 908.0].enumerated().map { (Double($0.offset), ink(at: $0.element, dark: key.dark), 1.0) }
            guard let gradient = shade(stops) else { return }
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 103),
                end: CGPoint(x: 0, y: 908),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }?.image
    }

    private static func strip(_ spark: NeronFace.Spark, level: Double, _ key: Key) -> Strip? {
        let rows = (spark.row - 1...spark.row + 1).filter { NeronFace.lines.indices.contains($0) }
        let area = rows.reduce(CGRect.null) { $0.union(NeronFace.lines[$1].boundingRect) }
        guard !area.isNull else { return nil }
        return draw(area.insetBy(dx: -2, dy: -2), key.density) { context in
            for row in rows {
                let line = NeronFace.lines[row]
                let bounds = line.boundingRect
                let stops = (0...16).map { step in
                    let along = Double(step) / 16
                    let ember = NeronFace.Ember(heat: spark.heat(row: row, along: along) * level, dark: key.dark)
                    return (along, ember.color, ember.alpha)
                }
                guard let gradient = shade(stops) else { continue }
                context.saveGState()
                context.addPath(line.cgPath)
                context.clip()
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: bounds.minX, y: 0),
                    end: CGPoint(x: bounds.maxX, y: 0),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
                context.restoreGState()
            }
        }
    }
}
