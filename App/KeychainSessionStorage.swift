import Foundation
import PortalCastCore
import Security

/// The session in the Keychain, readable by this app on this device only and never backed up; the
/// server's address, which is no secret, in the user defaults.
struct KeychainSessionStorage: SessionStorage {
    private static let serverKey = "server"

    private let service: String
    private let suite: String?

    /// `suite`: other defaults than the app's own, for tests.
    init(service: String = "session", suite: String? = nil) {
        self.service = service
        self.suite = suite
    }

    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    func readServer() -> String? { defaults.string(forKey: Self.serverKey) }

    func writeServer(_ server: String?) { defaults.set(server, forKey: Self.serverKey) }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "session"]
    }

    func readSession() -> Session? {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    func writeSession(_ session: Session?) {
        guard let session, let data = try? JSONEncoder().encode(session) else {
            SecItemDelete(item as CFDictionary)
            return
        }
        let change: [CFString: Any] = [
            kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        if SecItemUpdate(item as CFDictionary, change as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item.merging(change) { _, new in new } as CFDictionary, nil)
        }
    }
}
