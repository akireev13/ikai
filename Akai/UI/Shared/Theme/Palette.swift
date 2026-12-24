import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Palette {
    static let background = dynamic(0xFFFFFF, 0x15120F)
    static let backgroundTop = dynamic(0xFFFFFF, 0x3B3229)
    static let backgroundMiddle = dynamic(0xF0EFEE, 0x211C17)
    static let backgroundBottom = dynamic(0xDDDCDA, 0x070605)
    static let container = dynamic(0xFAFAF9, 0x221C17)
    static let containerHighest = dynamic(0xE9E8E6, 0x2E2620)
    static let card = dynamic(0xFCFCFB, 0x2E2620)
    static let cardRim = dynamic(0x1A1815, 0x000000, lightAlpha: 0.1, darkAlpha: 0)
    static let sidebar = dynamic(0xF3F2F1, 0x1A1612)
    static let userBubble = dynamic(0xFFFFFF, 0xFBF8F1, darkAlpha: 0.1)
    static let control = dynamic(0xE4E3E1, 0x382F28)
    static let border = dynamic(0xD9D7D4, 0x3D342C)
    static let divider = dynamic(0xE7E6E4, 0x29221D)
    static let groupedBackground = dynamic(0xF1F0EF, 0x110F0C)
    static let groupedRow = dynamic(0xFFFFFF, 0x1F1A16)
    static let text = dynamic(0x000000, 0xF1ECE4)
    static let secondaryText = dynamic(0x5F5C58, 0xA39B90)
    static let tertiaryText = dynamic(0x7F7C78, 0x6F675E)
    static let sectionHeader = dynamic(0x5F5C58, 0x8D857A)
    static let primary = dynamic(0x000000, 0xF1ECE4)
    static let onPrimary = dynamic(0xFFFFFF, 0x000000)
    static let accent = primary
    static let accentText = onPrimary
    static let success = dynamic(0x10A37F, 0x10A37F)
    static let warning = dynamic(0xF59E0B, 0xF59E0B)
    static let busy = dynamic(0xA98142, 0xE9BC62)
    static let busyFill = dynamic(0xA98142, 0xE9BC62, lightAlpha: 0.14, darkAlpha: 0.2)
    static let busyRim = dynamic(0xA98142, 0xE9BC62, lightAlpha: 0.5, darkAlpha: 0.5)
    static let ready = dynamic(0x4E8465, 0x7ED39A)
    static let readyFill = dynamic(0x4E8465, 0x7ED39A, lightAlpha: 0.14, darkAlpha: 0.18)
    static let readyRim = dynamic(0x4E8465, 0x7ED39A, lightAlpha: 0.45, darkAlpha: 0.5)
    static let danger = dynamic(0xE21313, 0xEF4444)
    static let dangerContainer = dynamic(0xE21313, 0xEF4444, lightAlpha: 0.12, darkAlpha: 0.24)
    static let orange = dynamic(0xFF9800, 0xFF9800)
    static let selection = ink(0.08, 0.13)
    static let brand = brandTop
    static let pressed = ink(0.13, 0.19)
    static let treeGuide = ink(0.3, 0.3)
    static let inlineCode = ink(0.07, 0.14)
    static let codeBackground = ink(0.04, 0.09)
    static var lightFill: LinearGradient {
        LinearGradient(colors: [backgroundTop, backgroundMiddle, backgroundBottom], startPoint: .top, endPoint: .bottom)
    }
    static let brandTop = dynamic(0x3B3229, 0x3B3229)
    static let brandBottom = dynamic(0x070605, 0x070605)
    static let onBrand = dynamic(0xFBF8F1, 0xFBF8F1)
    static let brandRim = dynamic(0xFFFFFF, 0xFBF8F1, lightAlpha: 0.12, darkAlpha: 0.2)
    static var brandFill: LinearGradient {
        LinearGradient(colors: [brandTop, brandBottom], startPoint: .top, endPoint: .bottom)
    }
    static let chromeTop = dynamic(0xFFFFFF, 0x2E2620)
    static let chromeBottom = dynamic(0xF8F8F7, 0x1F1A16)
    static let chromeRimTop = dynamic(0xE7E6E4, 0xFBF8F1, darkAlpha: 0.2)
    static let chromeRimBottom = dynamic(0xD5D3D0, 0xFBF8F1, darkAlpha: 0.1)
    static let chromeShadow = dynamic(0x1A1815, 0x000000, lightAlpha: 0.12, darkAlpha: 0)
    static var chromeFill: LinearGradient {
        LinearGradient(colors: [chromeTop, chromeBottom], startPoint: .top, endPoint: .bottom)
    }
    static var chromeRim: LinearGradient {
        LinearGradient(colors: [chromeRimTop, chromeRimBottom], startPoint: .top, endPoint: .bottom)
    }
    static let monogramTop = brandTop
    static let monogramBottom = brandBottom
    static let homeTop = brandTop
    static let homeBottom = brandBottom

    static func ink(_ light: CGFloat, _ dark: CGFloat) -> Color {
        dynamic(0x000000, 0xF1ECE4, lightAlpha: light, darkAlpha: dark)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
#if canImport(UIKit)
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
#elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark, alpha: darkAlpha) : NSColor(hex: light, alpha: lightAlpha)
        })
#endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
#elseif canImport(AppKit)
private extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
#endif

enum Metrics {
    static func type(_ size: CGFloat) -> CGFloat {
        size / CGFloat(TextScale.platformDefault)
    }

    static func sidebar(_ size: CGFloat) -> CGFloat {
        type(size) * (TextScale.isMac ? 14 / 17 : 1)
    }

    static let messageSize = type(17)
    static let userMessageSize = type(17)
    static let composerSize = type(17)
    static let control = type(44)
    static let column: CGFloat = 740
}

struct ChromeSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var shape: AnyShape
    var shadow: Bool

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(Palette.chromeFill)
                    .shadow(color: Palette.chromeShadow, radius: 8, y: 3)
                    .overlay(shape.stroke(Palette.chromeRim, lineWidth: 0.5))
            }
            .background {
                if shadow && colorScheme == .light {
                    ZStack {
                        shape
                            .fill(Color(white: 0, opacity: 24.0 / 255))
                            .padding(2)
                            .blur(radius: 8)
                            .offset(y: 4)
                        shape
                            .fill(Color(white: 0, opacity: 10.0 / 255))
                            .blur(radius: 2)
                            .offset(y: 1)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func chromeSurface(_ shape: some Shape, shadow: Bool = false) -> some View {
        modifier(ChromeSurface(shape: AnyShape(shape), shadow: shadow))
    }
}

struct ScreenBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if colorScheme == .dark {
            Palette.brandFill
        } else {
            Palette.lightFill
        }
    }
}

struct BrandSurface<S: InsettableShape>: View {
    var shape: S

    var body: some View {
        shape
            .fill(Palette.brandFill)
            .overlay(shape.strokeBorder(Palette.brandRim, lineWidth: 0.5))
    }
}

struct ComposerShape: Shape {
    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: min(24, rect.height / 2), style: .continuous).path(in: rect)
    }
}

struct ChromeFade: View {
    var edge: VerticalEdge

    var body: some View {
        let alphas: [Double] = edge == .top ? [0.92, 0.72, 0.28, 0] : [0, 0.28, 0.72, 0.92]
        let steps = Array(zip(alphas, [0, 0.3, 0.65, 1]))
        LinearGradient(
            stops: steps.map { Gradient.Stop(color: (edge == .top ? Palette.backgroundTop : Palette.backgroundBottom).opacity($0), location: $1) },
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}

private struct WindowWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var windowWidth: CGFloat {
        get { self[WindowWidthKey.self] }
        set { self[WindowWidthKey.self] = newValue }
    }
}

private struct WindowWidthReader: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.windowWidth, width)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
            } action: { value in
                width = value
            }
    }
}

extension View {
    func tracksWindowWidth() -> some View {
        modifier(WindowWidthReader())
    }

    func fitsWidth() -> some View {
        frame(minWidth: 0, maxWidth: .infinity)
    }
}
