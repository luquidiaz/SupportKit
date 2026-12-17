import Foundation
import os
import Security

/// Where the device id lives. The Keychain in production; a fake in tests.
protocol DeviceIDStore: Sendable {
    func load() -> String?
    @discardableResult func save(_ id: String) -> Bool
}

/// Generic-password item in the app's own Keychain. It survives deleting and
/// reinstalling the app, so a person keeps their tickets.
struct KeychainDeviceIDStore: DeviceIDStore {
    var service = "SupportKit"
    var account = "device_id"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ id: String) -> Bool {
        let data = Data(id.utf8)
        let update = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

/// The anonymous device id: a UUID v4 generated once and kept in the Keychain.
/// If the Keychain refuses (device locked right after boot), the id is still
/// stable for the life of the process and is saved on a later call.
final class DeviceIdentity: Sendable {
    static let shared = DeviceIdentity(store: KeychainDeviceIDStore())

    private let store: any DeviceIDStore
    private let makeID: @Sendable () -> String
    private let cache = OSAllocatedUnfairLock<String?>(initialState: nil)

    init(store: any DeviceIDStore, makeID: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() }) {
        self.store = store
        self.makeID = makeID
    }

    func deviceID() -> String {
        cache.withLock { cached in
            if let cached {
                return cached
            }
            if let stored = store.load(), UUID(uuidString: stored) != nil {
                cached = stored
                return stored
            }
            let id = makeID()
            store.save(id)
            cached = id
            return id
        }
    }
}
