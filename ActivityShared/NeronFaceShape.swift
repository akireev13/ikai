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
