#if os(macOS)
import AppKit
import ObjectiveC
import SwiftUI

struct FilePasteCatcher: NSViewRepresentable {
    let take: @MainActor () -> Bool

    func makeNSView(context: Context) -> FilePasteView {
        _ = NSTextView.catchFilePaste
        let view = FilePasteView()
        view.take = take
        return view
    }

    func updateNSView(_ view: FilePasteView, context: Context) {
        view.take = take
    }
}

final class FilePasteView: NSView {
    private static let live = NSHashTable<FilePasteView>.weakObjects()

    var take: (@MainActor () -> Bool)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            Self.live.remove(self)
        } else {
            Self.live.add(self)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    static func takes(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        return live.allObjects.contains { $0.window === window && $0.take?() == true }
    }
}

extension NSTextView {
    fileprivate static let catchFilePaste: Void = {
        let paste = #selector(NSTextView.paste(_:))
        let catching = #selector(NSTextView.pasteCatchingFiles(_:))
        guard let original = class_getInstanceMethod(NSTextView.self, paste),
              let ours = class_getInstanceMethod(NSTextView.self, catching) else { return }
        if class_addMethod(NSTextView.self, paste, method_getImplementation(ours), method_getTypeEncoding(ours)) {
            class_replaceMethod(NSTextView.self, catching, method_getImplementation(original), method_getTypeEncoding(original))
        } else {
            method_exchangeImplementations(original, ours)
        }
    }()

    @objc fileprivate func pasteCatchingFiles(_ sender: Any?) {
        if isFieldEditor, FilePasteView.takes(in: window) {
            setSelectedRange(NSRange(location: NSMaxRange(selectedRange()), length: 0))
            return
        }
        pasteCatchingFiles(sender)
    }
}
#endif
