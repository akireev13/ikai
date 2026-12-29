#if DEBUG && os(iOS)
import Foundation
import Security

@MainActor
enum ZashHook {
    static let accounts = ["credentials", "install-id", "watch-key"]
    static let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Akai/Cache", isDirectory: true)

    static func apply() {
        guard let phases = UserDefaults.standard.string(forKey: "Zash") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        for phase in phases.split(separator: "+").map(String.init) {
            switch phase {
            case "oldkeys": oldKeys()
            case "oldfiles": oldFiles()
            case "level": UserDefaults.standard.set("opus", forKey: "level")
            case "signin":
                let json = #"{"api_key":"zash-key-signin","name":"probe","display":"Probe"}"#
                do {
                    let key = try JSONDecoder().decode(HubKey.self, from: Data(json.utf8))
                    AccountStore.shared.signedIn(server: URL(string: "https://hub.example.invalid")!, key: key)
                } catch {
                    print("ZASH signin failed \(error)")
                }
            case "change": CredentialStore.save(credentials("zash-key-changed"))
            case "signout": CredentialStore.save(nil)
            case "savefiles":
                ChatCache.saveConversations([Conversation(id: "new", title: "New", updatedAt: Date())])
                ChatCache.saveMessages([], for: "new")
                ChatCache.saveProjects([])
            case "clear": ChatCache.clear()
            case "dump": dump()
            default: print("ZASH unknown \(phase)")
            }
        }
        UserDefaults.standard.synchronize()
        exit(0)
    }

    static func credentials(_ key: String) -> HubCredentials {
        HubCredentials(baseURL: URL(string: "https://hub.example.invalid")!, apiKey: key, name: "probe", display: "Probe", email: nil)
    }

    static func oldKeys() {
        let values = [try! JSONEncoder().encode(credentials("zash-key-old")), Data("ZASH-INSTALL".utf8), Data("{}".utf8)]
        for (account, value) in zip(accounts, values) {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Keychain.service, kSecAttrAccount as String: account]
            SecItemDelete(query as CFDictionary)
            var attributes = query
            attributes[kSecValueData as String] = value
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            print("ZASH add \(account) \(SecItemAdd(attributes as CFDictionary, nil))")
        }
    }

    static func oldFiles() {
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let list = try! JSONEncoder().encode([Conversation(id: "old", title: "Старый чат", updatedAt: Date())])
        for (name, data) in [("conversations", list), ("messages-old", Data("[]".utf8)), ("drafts", Data("{}".utf8))] {
            try! data.write(to: cache.appendingPathComponent(name + ".json"), options: .atomic)
        }
    }

    static func dump() {
        let started = Date()
        let chats = ChatCache.loadConversations().map(\.title)
        let spent = Int(Date().timeIntervalSince(started) * 1000)
        var line: [String: Any] = ["signed": AccountStore.shared.isSignedIn, "key": AccountStore.shared.credentials?.apiKey ?? "-", "stored": CredentialStore.load()?.apiKey ?? "-",
                                   "installed": UserDefaults.standard.bool(forKey: "installed"), "chats": chats, "ms": spent]
        var kinds: [String: String] = [:]
        for account in accounts {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Keychain.service, kSecAttrAccount as String: account, kSecReturnAttributes as String: true]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            kinds[account] = (item as? [String: Any]).flatMap { $0[kSecAttrAccessible as String] as? String } ?? "status \(status)"
        }
        line["kinds"] = kinds
        var fresh = URL(fileURLWithPath: cache.path, isDirectory: true)
        fresh.removeAllCachedResourceValues()
        line["excluded"] = (try? fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup ?? false
        var files: [String: String] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? [] {
            let attributes = try? FileManager.default.attributesOfItem(atPath: cache.appendingPathComponent(name).path)
            files[name] = (attributes?[.protectionKey] as? FileProtectionType)?.rawValue ?? "none"
        }
        line["files"] = files
        let data = try! JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes])
        print("ZASH " + String(decoding: data, as: UTF8.self))
    }
}
#endif
