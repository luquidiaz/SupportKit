import Foundation
import os
import Security

/// A generic-password item in the app's own Keychain.
struct KeychainItem: Sendable {
    var service: String
    var account: String
    /// `true`: never leaves this device (not in backups restored elsewhere).
    var thisDeviceOnly = false

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func load() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    func save(_ data: Data) -> Bool {
        let update = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = thisDeviceOnly ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

/// Where the device id lives. The Keychain in production; a fake in tests.
protocol DeviceIDStore: Sendable {
    func load() -> String?
    @discardableResult func save(_ id: String) -> Bool
}

/// The device id in the Keychain. It survives deleting and reinstalling the app, so a person keeps their tickets.
struct KeychainDeviceIDStore: DeviceIDStore {
    var service = "SupportKit"
    var account = "device_id"

    private var item: KeychainItem { KeychainItem(service: service, account: account) }

    func load() -> String? {
        item.load().flatMap { String(data: $0, encoding: .utf8) }
    }

    func save(_ id: String) -> Bool {
        item.save(Data(id.utf8))
    }

    func delete() {
        item.delete()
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
