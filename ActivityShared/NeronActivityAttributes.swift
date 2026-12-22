#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

struct NeronActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var startedAt: Double
        var title: String

        init(phase: String, startedAt: Double, title: String) {
            self.phase = phase
            self.startedAt = startedAt
            self.title = title
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            phase = (try? container.decodeIfPresent(String.self, forKey: .phase)) ?? "thinking"
            startedAt = (try? container.decodeIfPresent(Double.self, forKey: .startedAt)) ?? Date().timeIntervalSince1970
            title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        }

        var thinking: Bool {
            phase != "done"
        }

        var startDate: Date {
            Date(timeIntervalSince1970: startedAt)
        }
    }

    var session: String

    static let typeName = "NeronActivityAttributes"

    static func link(_ session: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "ikai"
        parts.host = "chat"
        parts.queryItems = [URLQueryItem(name: "id", value: session)]
        return parts.url
    }
}

enum NeronActivityHooks {
    @MainActor static var stop: ((String) async -> Void)?
}

struct StopNeronIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop Neron"
    static var isDiscoverable = false

    @Parameter(title: "Chat")
    var session: String

    init() {
        session = ""
    }

    init(session: String) {
        self.session = session
    }

    func perform() async throws -> some IntentResult {
        if let stop = await NeronActivityHooks.stop {
            await stop(session)
        }
        return .result()
    }
}
#endif
