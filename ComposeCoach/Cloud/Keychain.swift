import Foundation
import Security

/// API keys live only in this iPhone's keychain (never in UserDefaults, logs or the repository).
enum Keychain {
    /// The app's bundle id, so every fork keeps its own keychain entries.
    private static let service = Bundle.main.bundleIdentifier ?? "ComposeCoach"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Last four characters, for showing which key is saved.
    static func hint(_ account: String) -> String? {
        guard let key = read(account), key.count >= 4 else { return nil }
        return "····" + String(key.suffix(4))
    }
}

/// In-memory view of the saved keys, so the camera loop never touches the keychain.
final class APIKeys: ObservableObject {
    static let shared = APIKeys()

    /// "····abcd" for each provider that has a key.
    @Published private(set) var hints: [LLMProviderID: String] = [:]
    private var cache: [LLMProviderID: String] = [:]

    private init() {
        for provider in LLMProviderID.allCases {
            if let key = Keychain.read(provider.keychainAccount) {
                cache[provider] = key
                hints[provider] = Keychain.hint(provider.keychainAccount)
            }
        }
    }

    func key(for provider: LLMProviderID) -> String? { cache[provider] }

    func has(_ provider: LLMProviderID) -> Bool { cache[provider] != nil }

    @discardableResult
    func save(_ raw: String, for provider: LLMProviderID) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, Keychain.save(key, account: provider.keychainAccount) else { return false }
        cache[provider] = key
        hints[provider] = Keychain.hint(provider.keychainAccount)
        return true
    }

    func delete(_ provider: LLMProviderID) {
        Keychain.delete(provider.keychainAccount)
        cache[provider] = nil
        hints[provider] = nil
    }
}
