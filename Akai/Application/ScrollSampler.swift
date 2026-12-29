#if DEBUG
import SwiftUI
import QuartzCore
#if os(macOS)
import AppKit
typealias SampledView = NSView
#else
import UIKit
typealias SampledView = UIView
#endif

final class SampledRowView: SampledView {
    var row = ""
    var first = false
    var last = false

#if os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ScrollSampler.shared.track(self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
#else
    override func didMoveToWindow() {
        super.didMoveToWindow()
        ScrollSampler.shared.track(self)
    }
#endif
}

struct SampledRow {
    let id: String
    let first: Bool
    let last: Bool

    @MainActor
    private func fill(_ view: SampledRowView) {
        view.row = id
        view.first = first
        view.last = last
    }
}

#if os(macOS)
extension SampledRow: NSViewRepresentable {
    func makeNSView(context: Context) -> SampledRowView {
        SampledRowView()
    }

    func updateNSView(_ view: SampledRowView, context: Context) {
        fill(view)
    }
}
#else
extension SampledRow: UIViewRepresentable {
    func makeUIView(context: Context) -> SampledRowView {
        let view = SampledRowView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SampledRowView, context: Context) {
        fill(view)
    }
}
#endif

@MainActor
final class ScrollSampler: NSObject {
    static let shared = ScrollSampler()

    private let rows = NSHashTable<SampledRowView>.weakObjects()
    private var link: CADisplayLink?
    private var written = ""
    private var ticked: CFTimeInterval = 0
    private var due = false
#if os(iOS)
    private var early = ""
#endif
    private var spent: (main: UInt64, app: UInt64) = (0, 0)

    func track(_ view: SampledRowView) {
        guard view.window != nil else { return }
        rows.add(view)
        guard link == nil else { return }
#if os(macOS)
        guard let link = (view.window?.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(tick(_:))) else { return }
#else
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
#endif
        link.add(to: .main, forMode: .common)
        self.link = link
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.due else { return }
                self.due = false
                self.sample()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let used = (main: clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), app: clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID))
        let work = ScrollLog.collect()
        if ticked > 0, now - ticked > 0.1 {
            ScrollLog.note("stall \(Int((now - ticked) * 1000)) main \((used.main - spent.main) / 1_000_000) app \((used.app - spent.app) / 1_000_000) \(work)")
        }
        ticked = now
        spent = used
#if os(iOS)
        sample(before: true)
#endif
        due = true
    }

    private func sample(before: Bool = false) {
        var places: [(min: CGFloat, max: CGFloat, text: String)] = []
        var head = ""
        for view in rows.allObjects where view.window != nil {
#if os(macOS)
            guard let scroll = view.enclosingScrollView else { continue }
            let clip = scroll.contentView
            let frame = view.convert(view.bounds, to: clip)
            let origin = clip.bounds.minY
            let height = clip.bounds.height
            let insets = (top: scroll.contentInsets.top, bottom: scroll.contentInsets.bottom)
            let content = scroll.documentView?.frame.height ?? 0
            let alpha = scroll.alphaValue
#else
            var parent = view.superview
            while let current = parent, !(current is UIScrollView) {
                parent = current.superview
            }
            guard let scroll = parent as? UIScrollView, let shown = view.layer.presentation(), let area = scroll.layer.presentation() else { continue }
            let frame = shown.convert(shown.bounds, to: area)
            let origin = area.bounds.minY
            let height = scroll.bounds.height
            let insets = (top: scroll.adjustedContentInset.top, bottom: scroll.adjustedContentInset.bottom)
            let content = scroll.contentSize.height
            let alpha = scroll.alpha
#endif
            head = String(format: "o=%.1f c=%.1f t=%.1f b=%.1f a=%.1f", origin, content, insets.top, height - insets.bottom, alpha)
            let top = frame.minY - origin
            let bottom = frame.maxY - origin
            let mark = (view.first ? "^" : "") + (view.last ? "$" : "")
            places.append((top, bottom, String(format: "%@%@:%.1f:%.1f", view.row, mark, top, bottom)))
        }
        guard !places.isEmpty else { return }
        let text = head + " | " + places.sorted { $0.min < $1.min }.map(\.text).joined(separator: " ")
#if os(iOS)
        if before {
            guard text != early else { return }
            early = text
            ScrollLog.note("early \(text)")
            return
        }
#endif
        guard text != written else { return }
        written = text
        ScrollLog.note("frame \(text)")
    }
}
#endif
