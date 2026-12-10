import Foundation
import Security

enum KeyStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.azoezoe.zoe-meet.ios",
        kSecAttrAccount as String: "openai"
    ]
    static var hasKey: Bool {
        var q = query; q[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }
    static func read() throws -> String {
        var q = query; q[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            throw NSError(domain: "ZoeMeet.Keychain", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "無法讀取 OpenAI key，請在設定重新貼上並儲存。"])
        }
        return key
    }
    static func save(_ value: String) throws {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("sk-"), !key.contains(where: { $0.isWhitespace }) else {
            throw NSError(domain: "ZoeMeet.Keychain", code: 1, userInfo: [NSLocalizedDescriptionKey: "請填入 OpenAI API key（sk- 開頭）。"])
        }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes, uniquingKeysWith: { _, b in b }) as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: "ZoeMeet.Keychain", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "鑰匙圈儲存失敗（\(status)）。"])
        }
    }
}
