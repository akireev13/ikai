#if os(iOS)
import Foundation

struct NeronWidgetChat: Codable, Hashable, Identifiable {
    enum State: String, Codable {
        case waiting
        case thinking
        case background
        case unread
        case idle
    }

    var id: String
    var title: String
    var state: State
    var fresh = false
}

struct NeronWidgetSnapshot: Codable, Hashable {
    enum Status: String, Codable {
        case signedOut
        case offline
        case ready
    }

    var status: Status
    var chats: [NeronWidgetChat]
    var updatedAt: Date

    static let signedOut = NeronWidgetSnapshot(status: .signedOut, chats: [], updatedAt: .now)
    static let offline = NeronWidgetSnapshot(status: .offline, chats: [], updatedAt: .now)

    static let sample = NeronWidgetSnapshot(status: .ready, chats: [
        NeronWidgetChat(id: "c1", title: "План на неделю", state: .thinking),
        NeronWidgetChat(id: "c2", title: "Письмо поставщику", state: .unread),
        NeronWidgetChat(id: "c3", title: "Идеи для отпуска", state: .idle),
    ], updatedAt: .now)

    var thinking: [NeronWidgetChat] {
        chats.filter { $0.state == .thinking }
    }

    var waiting: [NeronWidgetChat] {
        chats.filter { $0.state == .waiting }
    }

    var background: [NeronWidgetChat] {
        chats.filter { $0.state == .background }
    }

    var unread: [NeronWidgetChat] {
        chats.filter { $0.state == .unread || ($0.state == .background && $0.fresh) }
    }

    var lead: NeronWidgetChat? {
        waiting.first ?? thinking.first ?? background.first ?? unread.first
    }

    var answering: Bool {
        !thinking.isEmpty || !waiting.isEmpty
    }

    var busy: Bool {
        answering || !background.isEmpty
    }

    func rows(_ limit: Int) -> [NeronWidgetChat] {
        Array(chats.prefix(limit))
    }

    static func parse(_ data: Data, now: Date = .now) -> NeronWidgetSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let items: [[String: Any]]
        if let list = object as? [[String: Any]] {
            items = list
        } else if let root = object as? [String: Any],
                  let list = ["data", "sessions", "items"].lazy.compactMap({ root[$0] as? [[String: Any]] }).first {
            items = list
        } else {
            return nil
        }
        var found: [(chat: NeronWidgetChat, rank: Int, date: Double)] = []
        for item in items {
            guard let id = (item["id"] as? String) ?? (item["session_id"] as? String), !id.isEmpty else { continue }
            if (item["archived"] as? Bool) == true || (item["hidden"] as? Bool) == true {
                continue
            }
            let title = ((item["title"] as? String) ?? (item["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let runs = (item["runs"] as? [[String: Any]] ?? []).compactMap { $0["status"] as? String }
            let jobs = (item["background"] as? [[String: Any]] ?? []).filter { $0["task_id"] != nil || $0["id"] != nil }
            let fresh = (item["unread"] as? Bool) == true
            let state: NeronWidgetChat.State
            if runs.contains("waiting_for_approval") {
                state = .waiting
            } else if runs.contains(where: { $0 == "running" || $0 == "queued" }) {
                state = .thinking
            } else if !jobs.isEmpty {
                state = .background
            } else if fresh {
                state = .unread
            } else {
                state = .idle
            }
            let rank: Int
            switch state {
            case .waiting: rank = 0
            case .thinking: rank = 1
            case .background: rank = 2
            case .unread: rank = 3
            case .idle: rank = 4
            }
            let date = ["last_active", "updated_at", "started_at"].lazy.compactMap { key -> Double? in
                if let number = item[key] as? NSNumber {
                    return number.doubleValue
                }
                if let text = item[key] as? String {
                    return Double(text) ?? ISO8601DateFormatter().date(from: text)?.timeIntervalSince1970
                }
                return nil
            }.first ?? 0
            found.append((NeronWidgetChat(id: id, title: String(title.prefix(80)), state: state, fresh: fresh), rank, date))
        }
        let ordered = found.sorted { left, right in
            left.rank != right.rank ? left.rank < right.rank : left.date > right.date
        }
        let busy = ordered.filter { $0.rank < 4 }.prefix(12).map(\.chat)
        let recent = ordered.filter { $0.rank == 4 }.prefix(max(0, 3 - busy.count)).map(\.chat)
        return NeronWidgetSnapshot(status: .ready, chats: busy + recent, updatedAt: now)
    }
}
#endif
