import SwiftUI
import MarkdownUI

final class RenderMemo<Value> {
    private final class Box {
        let value: Value

        init(_ value: Value) {
            self.value = value
        }
    }

    private let cache = NSCache<NSString, Box>()

    init(count: Int, bytes: Int) {
        cache.countLimit = count
        cache.totalCostLimit = bytes
    }

    func value(for key: String, make: () -> Value) -> Value {
        let name = key as NSString
        if let known = cache.object(forKey: name) {
            return known.value
        }
        let value = make()
        cache.setObject(Box(value), forKey: name, cost: key.utf8.count)
        return value
    }
}

enum MarkdownMemo {
    private static let parsed = RenderMemo<MarkdownContent>(count: 240, bytes: 3_000_000)

    static func content(_ text: String) -> MarkdownContent {
        parsed.value(for: text) { MarkdownContent(text) }
    }
}
