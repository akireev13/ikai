import Foundation
import Security

enum Keychain {
    static let service = "dev.kireyeu.ikai"

#if os(iOS)
    private static let access = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
#else
    private static let access = kSecAttrAccessibleAfterFirstUnlock
#endif

    private static func entry(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func data(for account: String) -> Data? {
        var query = entry(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    @discardableResult
    static func set(_ data: Data?, for account: String) -> Bool {
        let query = entry(account)
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        var changes: [String: Any] = [kSecValueData as String: data]
#if os(iOS)
        changes[kSecAttrAccessible as String] = access
#endif
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var fresh = query
        fresh[kSecValueData as String] = data
        fresh[kSecAttrAccessible as String] = access
        return SecItemAdd(fresh as CFDictionary, nil) == errSecSuccess
    }

#if os(iOS)
    static func keepOnThisDevice(_ account: String) -> Bool {
        let status = SecItemUpdate(entry(account) as CFDictionary, [kSecAttrAccessible as String: access] as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
#endif
}

enum CredentialStore {
    private static let account = "credentials"

    static func load() -> HubCredentials? {
        guard let data = Keychain.data(for: account) else { return nil }
        return try? JSONDecoder().decode(HubCredentials.self, from: data)
    }

    static func save(_ credentials: HubCredentials?) {
        Keychain.set(credentials.flatMap { try? JSONEncoder().encode($0) }, for: account)
    }
}
