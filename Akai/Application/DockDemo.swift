#if DEBUG && os(macOS)
import SwiftUI

enum DockDemo {
    static var isOn: Bool {
        DemoMode.screen == "dock"
    }

    static let moods: [DockFace.Mood] = [.thinking, .waiting, .done, .calm]
}

struct DockDemoView: View {
    var body: some View {
        VStack(spacing: 24) {
            row(background: false)
            row(background: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func row(background: Bool) -> some View {
        let side: CGFloat = 160
        return HStack(spacing: side / 5) {
            ForEach(DockDemo.moods, id: \.self) { mood in
                Image(nsImage: DockFace.image(mood, background: background) ?? NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: side, height: side)
            }
        }
        .padding(side / 5)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: side / 4, style: .continuous))
    }
}
#endif
