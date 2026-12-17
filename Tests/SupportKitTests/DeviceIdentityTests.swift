import Foundation
import Testing
@testable import SupportKit

/// The Keychain needs an app host: a bare test bundle gets errSecMissingEntitlement (-34018).
/// These cases are skipped here and run for real in `Example` (SupportExampleTests).
let keychainIsAvailable: Bool = {
    let probe = KeychainDeviceIDStore(service: "SupportKitTests.probe.\(UUID().uuidString)", account: "probe")
    defer { probe.delete() }
    return probe.save("probe")
}()

@Suite("Device id")
struct DeviceIdentityTests {

    @Test func generatesAUUIDv4AndKeepsIt() throws {
        let store = InMemoryDeviceIDStore()
        let identity = DeviceIdentity(store: store)
        let first = identity.deviceID()
        let uuid = try #require(UUID(uuidString: first))
        #expect(first.split(separator: "-")[2].first == "4", "\(uuid) is not v4")
        #expect(identity.deviceID() == first)
        #expect(store.saveCount == 1)
    }

    @Test func aNewInstanceReadsTheSavedId() {
        let store = InMemoryDeviceIDStore()
        let first = DeviceIdentity(store: store).deviceID()
        #expect(DeviceIdentity(store: store).deviceID() == first)
    }

    @Test func anInvalidStoredValueIsReplaced() {
        let store = InMemoryDeviceIDStore("not-a-uuid")
        let id = DeviceIdentity(store: store).deviceID()
        #expect(UUID(uuidString: id) != nil)
        #expect(store.load() == id)
    }

    @Test func staysStableWhenTheKeychainRefusesToSave() {
        struct Refusing: DeviceIDStore {
            func load() -> String? { nil }
            func save(_ id: String) -> Bool { false }
        }
        let identity = DeviceIdentity(store: Refusing())
        #expect(identity.deviceID() == identity.deviceID())
    }

    @Test(.enabled(if: keychainIsAvailable, "needs an app host"))
    func keychainStoreRoundTripsAndSurvivesANewInstance() {
        let store = KeychainDeviceIDStore(service: "SupportKitTests.\(UUID().uuidString)", account: "device_id")
        defer { store.delete() }
        #expect(store.load() == nil)
        #expect(store.save("5b7a1f0e-1111-4222-8333-944455556666"))
        #expect(KeychainDeviceIDStore(service: store.service, account: store.account).load() == "5b7a1f0e-1111-4222-8333-944455556666")
        #expect(store.save("a0a0a0a0-1111-4222-8333-944455556666"))
        #expect(store.load() == "a0a0a0a0-1111-4222-8333-944455556666")
    }

    @Test(.enabled(if: keychainIsAvailable, "needs an app host"))
    func identityOnTopOfTheKeychainIsStable() {
        let store = KeychainDeviceIDStore(service: "SupportKitTests.\(UUID().uuidString)", account: "device_id")
        defer { store.delete() }
        let first = DeviceIdentity(store: store).deviceID()
        #expect(DeviceIdentity(store: store).deviceID() == first)
    }
}
