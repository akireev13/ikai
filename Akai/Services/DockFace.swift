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

    private struct Look: Equatable {
        var mood = Mood.calm
        var background = false
    }

    private static var shown = Look()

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
        show(Look(mood: mood, background: conversations.contains { !$0.background.isEmpty }))
        let push = PushCenter.shared
        push.setBadge(push.enabled ? conversations.filter(\.unread).count : 0)
    }

    static func reset() {
        show(Look())
    }

    static func image(_ mood: Mood, background: Bool = false) -> NSImage? {
        guard mood != .calm || background else { return nil }
        let renderer = ImageRenderer(content: DockFaceView(icon: NSApp.applicationIconImage, mood: mood, background: background))
        renderer.scale = 2
        return renderer.nsImage
    }

    private static func show(_ look: Look) {
        guard look != shown else { return }
        shown = look
        let tile = NSApp.dockTile
        if let image = image(look.mood, background: look.background) {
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
    let background: Bool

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
            if background {
                RoundedRectangle(cornerRadius: 195 * scale, style: .continuous)
                    .strokeBorder(NeronFace.gold(dark: true), lineWidth: 40 * scale)
                    .frame(width: 844 * scale, height: 844 * scale)
                    .offset(x: 90 * scale, y: 90 * scale)
                    .frame(width: 256, height: 256, alignment: .topLeading)
                    .mask {
                        Image(nsImage: icon)
                            .resizable()
                    }
            }
            if mood == .thinking {
                ZStack(alignment: .topLeading) {
                    NeronGlow(dark: true, side: face.width)
                        .offset(x: face.minX, y: face.minY)
                    Canvas { context, canvas in
                        Self.place(&context, canvas)
                        for line in NeronFace.lines {
                            context.fill(line, with: NeronFace.ink(dark: true))
                        }
                        NeronFace.embers(&context, dark: true)
                    }
                }
                .frame(width: 256, height: 256, alignment: .topLeading)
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
