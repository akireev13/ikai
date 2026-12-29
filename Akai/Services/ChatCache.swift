import Foundation

enum ChatCache {
    private static let place = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("Akai/Cache", isDirectory: true)

    private static let sealed: Void = {
        guard let place, FileManager.default.fileExists(atPath: place.path) else { return }
        guard (try? place.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup != true else { return }
#if os(iOS)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? [] where name != "drafts.json" {
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: place.appendingPathComponent(name).path)
        }
#endif
        seal(place)
    }()

    private static var folder: URL? {
        _ = sealed
        guard let place else { return nil }
        if !FileManager.default.fileExists(atPath: place.path) {
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            seal(place)
        }
        return place
    }

    private static func seal(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private static var closed: Data.WritingOptions {
#if os(iOS)
        [.atomic, .completeFileProtectionUnlessOpen]
#else
        .atomic
#endif
    }

    static var used: Bool {
        guard let place else { return false }
        return FileManager.default.fileExists(atPath: place.appendingPathComponent("conversations.json").path)
    }

    private static func file(_ name: String) -> URL? {
        let safe = name.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" }
        return folder?.appendingPathComponent(String(safe) + ".json")
    }

    static func loadConversations() -> [Conversation] {
        guard let url = file("conversations"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Conversation].self, from: data)) ?? []
    }

    static func saveConversations(_ conversations: [Conversation]) {
        guard let url = file("conversations"), let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: url, options: closed)
    }

    static func loadProjects() -> [HubProject] {
        guard let url = file("projects"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([HubProject].self, from: data)) ?? []
    }

    static func saveProjects(_ projects: [HubProject]) {
        guard let url = file("projects"), let data = try? JSONEncoder().encode(projects) else { return }
        try? data.write(to: url, options: closed)
    }

    static func loadMessages(_ sessionID: String) -> [ChatMessage] {
        guard let url = file("messages-" + sessionID), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ChatMessage].self, from: data)) ?? []
    }

    static func saveMessages(_ messages: [ChatMessage], for sessionID: String) {
        guard let url = file("messages-" + sessionID), let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: url, options: closed)
    }

    static func removeMessages(_ sessionID: String) {
        guard let url = file("messages-" + sessionID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func loadDrafts() -> [String: SavedDraft] {
        guard let url = file("drafts"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: SavedDraft].self, from: data)) ?? [:]
    }

    static func saveDrafts(_ drafts: [String: SavedDraft]) {
        guard let url = file("drafts") else { return }
        if drafts.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
