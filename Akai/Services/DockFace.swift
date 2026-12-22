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
        let glow: (spots: [NeronFace.Glow], color: Color)
        switch mood {
        case .calm:
            return nil
        case .thinking:
            glow = (NeronFace.eyeGlow, NeronFace.gold(dark: true))
        case .waiting:
            glow = (NeronFace.mouthGlow, NeronFace.gold(dark: true))
        case .done:
            glow = (NeronFace.eyeGlow, NeronFace.color(0x7ED39A))
        }
        let renderer = ImageRenderer(content: DockFaceView(icon: NSApp.applicationIconImage, spots: glow.spots, color: glow.color))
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
    let spots: [NeronFace.Glow]
    let color: Color

    var body: some View {
        ZStack {
            Image(nsImage: icon)
                .resizable()
            Canvas { context, canvas in
                let scale = canvas.width / 1024
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: 100, y: 100)
                context.scaleBy(x: 824 / 1024, y: 824 / 1024)
                context.drawLayer { layer in
                    NeronFace.glow(&layer, spots, color: color)
                    layer.blendMode = .destinationOut
                    for line in NeronFace.lines {
                        layer.fill(line, with: .color(.black))
                    }
                }
            }
        }
        .frame(width: 256, height: 256)
    }
}
#endif
