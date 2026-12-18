import Foundation
import Testing
@testable import SupportKit

/// Runs inside the app host, where the Keychain exists (a bare package test bundle can't use it).
@Suite("Keychain device id (app host)")
struct KeychainTests {

    @Test func roundTripsAndSurvivesANewInstance() {
        let store = KeychainDeviceIDStore(service: "SupportExampleTests.\(UUID().uuidString)", account: "device_id")
        defer { store.delete() }
        #expect(store.load() == nil)
        #expect(store.save("5b7a1f0e-1111-4222-8333-944455556666"))
        #expect(KeychainDeviceIDStore(service: store.service, account: store.account).load() == "5b7a1f0e-1111-4222-8333-944455556666")
        #expect(store.save("a0a0a0a0-1111-4222-8333-944455556666"))
        #expect(store.load() == "a0a0a0a0-1111-4222-8333-944455556666")
    }

    @Test func theDeviceIdIsGeneratedOnceAndReadBack() {
        let store = KeychainDeviceIDStore(service: "SupportExampleTests.\(UUID().uuidString)", account: "device_id")
        defer { store.delete() }
        let first = DeviceIdentity(store: store).deviceID()
        #expect(UUID(uuidString: first) != nil)
        #expect(DeviceIdentity(store: store).deviceID() == first)
    }

    @Test func theSessionStaysOnThisDevice() {
        let store = KeychainSessionStore(appSlug: "tests-\(UUID().uuidString)")
        defer { store.clear() }
        #expect(store.load() == nil)
        let session = StoredSession(token: "sps_TEST", expiresAt: Date(timeIntervalSince1970: 1_893_456_000), fingerprint: "{}")
        store.save(session)
        #expect(store.load() == session)
        store.clear()
        #expect(store.load() == nil)
    }
}
