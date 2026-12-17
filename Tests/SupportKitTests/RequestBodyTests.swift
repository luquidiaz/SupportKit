import Foundation
import Testing
@testable import SupportKit

@Suite("Session request body")
struct RequestBodyTests {

    private func json(_ request: SupportSessionRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func usesTheContractKeys() throws {
        let request = SupportSessionRequest(
            deviceID: "5b7a1f0e-1111-4222-8333-944455556666",
            info: .fixture,
            purchaserID: "$RCAnonymousID:abc",
            entitlements: ["premium"]
        )
        let body = try json(request)
        #expect(body["device_id"] as? String == "5b7a1f0e-1111-4222-8333-944455556666")
        #expect(body["locale"] as? String == "es-AR")
        #expect(body["platform"] as? String == "ios")
        #expect(body["app_version"] as? String == "2.3.1")
        #expect(body["build"] as? String == "45")
        #expect(body["os_version"] as? String == "26.1")
        #expect(body["device_model"] as? String == "iPhone17,1")
        #expect(body["purchaser_id"] as? String == "$RCAnonymousID:abc")
        #expect(body["entitlements"] as? [String] == ["premium"])
        #expect(body.count == 9)
    }

    @Test func omitsPurchaserAndEntitlementsWhenAbsent() throws {
        let body = try json(SupportSessionRequest(deviceID: "x", info: .fixture))
        #expect(body["purchaser_id"] == nil)
        #expect(body["entitlements"] == nil)
        #expect(body.count == 7)
    }

    @Test func deviceInfoReadsTheBundleAndTheLanguage() {
        let info = SupportDeviceInfo.current(preferredLanguages: ["pt-BR", "en"])
        #expect(info.locale == "pt-BR")
        #expect(!info.osVersion.isEmpty)
        #expect(!info.deviceModel.isEmpty)
        #expect(SupportDeviceInfo.current(preferredLanguages: []).locale == "en")
    }

    @Test func osVersionDropsAZeroPatch() {
        #expect(SupportDeviceInfo.osVersionString(OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0)) == "26.1")
        #expect(SupportDeviceInfo.osVersionString(OperatingSystemVersion(majorVersion: 17, minorVersion: 6, patchVersion: 1)) == "17.6.1")
    }

    @Test func simulatorModelComesFromTheEnvironment() {
        #expect(SupportDeviceInfo.hardwareIdentifier(environment: ["SIMULATOR_MODEL_IDENTIFIER": "iPhone17,3"]) == "iPhone17,3")
    }

    @Test func parsesRFC3339WithAndWithoutFractions() {
        #expect(SupportSession.parseDate("2026-12-17T10:00:00Z") != nil)
        #expect(SupportSession.parseDate("2026-12-17T10:00:00.123Z") != nil)
        #expect(SupportSession.parseDate("2026-12-17T07:00:00-03:00") != nil)
        #expect(SupportSession.parseDate("tomorrow") == nil)
    }
}
