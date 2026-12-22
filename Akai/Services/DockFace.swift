#if os(macOS)
import AppKit
import SwiftUI

@MainActor
enum DockFace {
    enum Mood {
        case calm
        case thinking
        case waiting
        case done
    }

    private static var shown = Mood.calm

    static func update(_ conversations: [HubSession]) {
        let runs = conversations.flatMap(\.runs)
        let mood: Mood
        if runs.contains(where: { $0.status == .waiting }) {
            mood = .waiting
        } else if !runs.isEmpty {
            mood = .thinking
        } else if conversations.contains(where: \.unread) {
            mood = .done
        } else {
            mood = .calm
        }
        show(mood)
        let push = PushCenter.shared
        push.setBadge(push.enabled ? conversations.filter(\.unread).count : 0)
    }

    static func reset() {
        show(.calm)
    }

    static func image(_ mood: Mood) -> NSImage? {
        guard mood != .calm else { return nil }
        let renderer = ImageRenderer(content: DockFaceView(icon: NSApp.applicationIconImage, mood: mood))
        renderer.scale = 2
        return renderer.nsImage
    }

    private static func show(_ mood: Mood) {
        guard mood != shown else { return }
        shown = mood
        let tile = NSApp.dockTile
        if let image = image(mood) {
            let view = NSImageView(image: image)
            view.imageScaling = .scaleProportionallyUpOrDown
            tile.contentView = view
        } else {
            tile.contentView = nil
        }
        tile.display()
    }
}

private struct DockFaceView: View {
    let icon: NSImage
    let mood: DockFace.Mood

    var body: some View {
        let scale = 256.0 / 1024
        let zoom = 824.0 / 1024
        let face = CGRect(
            x: (100 + NeronFace.box.minX * zoom) * scale,
            y: (100 + NeronFace.box.minY * zoom) * scale,
            width: NeronFace.box.width * zoom * scale,
            height: NeronFace.box.height * zoom * scale
        )
        ZStack(alignment: .topLeading) {
            Image(nsImage: icon)
                .resizable()
            if mood == .thinking {
                ZStack(alignment: .topLeading) {
                    NeronCastLight(color: NeronFace.gold(dark: true), unit: face.width / 380)
                        .frame(width: face.width, height: face.height)
                        .offset(x: face.minX, y: face.minY)
                    Canvas { context, canvas in
                        Self.place(&context, canvas)
                        for line in NeronFace.lines {
                            context.fill(line, with: .color(.black))
                        }
                    }
                    .blendMode(.destinationOut)
                }
                .frame(width: 256, height: 256, alignment: .topLeading)
                .compositingGroup()
                .mask {
                    Image(nsImage: icon)
                        .resizable()
                }
            } else {
                Canvas { context, canvas in
                    Self.place(&context, canvas)
                    switch mood {
                    case .waiting, .done:
                        NeronFace.bubble(&context, color: mood == .done ? NeronFace.green(dark: true) : NeronFace.gold(dark: true))
                        NeronFace.bubbleMark(&context, check: mood == .done)
                    case .thinking, .calm:
                        break
                    }
                }
            }
        }
        .frame(width: 256, height: 256)
    }

    private static func place(_ context: inout GraphicsContext, _ canvas: CGSize) {
        let scale = canvas.width / 1024
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 100, y: 100)
        context.scaleBy(x: 824 / 1024, y: 824 / 1024)
    }
}
#endif
