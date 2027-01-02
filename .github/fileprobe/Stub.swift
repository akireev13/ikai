import Foundation

struct ChatAttachment {
    var name: String
    var size: Int64?
    var url: URL?
    var cacheKey: String?
}

enum FileDownloader {
    static func cachedCopy(of remote: URL, name: String, key: String?) -> URL? {
        nil
    }

    static func store(_ temporary: URL, response: URLResponse?, for remote: URL, name: String, key: String?) throws -> URL {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: temporary, to: place)
        return place
    }
}
