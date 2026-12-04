import CapCore
import CryptoKit
import Foundation
import Security

enum EndpointKeys {
    private static let service = "app.localcap.Cap.endpoint"

    static func read(for profile: EndpointProfile) throws -> String? {
        var query = attributes(for: profile)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func write(_ key: String, for profile: EndpointProfile) throws {
        let query = attributes(for: profile)
        let data = Data(key.utf8)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove(for profile: EndpointProfile) throws {
        let status = SecItemDelete(attributes(for: profile) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    static func sameScope(_ lhs: EndpointProfile, _ rhs: EndpointProfile) -> Bool {
        account(for: lhs) == account(for: rhs)
    }

    private static func attributes(for profile: EndpointProfile) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account(for: profile)]
    }

    private static func account(for profile: EndpointProfile) -> String {
        let scope = Data((profile.address + "|" + profile.auth.rawValue).utf8)
        return profile.id.uuidString + "|" + SHA256.hash(data: scope).description
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)."
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}
