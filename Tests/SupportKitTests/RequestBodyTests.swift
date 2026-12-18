import Foundation
import Testing
import UIKit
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
        #expect(body["client"] as? String == "native")
        #expect(body.count == 10)
    }

    @Test func omitsPurchaserAndEntitlementsWhenAbsent() throws {
        let body = try json(SupportSessionRequest(deviceID: "x", info: .fixture))
        #expect(body["purchaser_id"] == nil)
        #expect(body["entitlements"] == nil)
        #expect(body.count == 8)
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

    @Test func parsesRFC3339WithAnyFraction() throws {
        #expect(SupportDates.parse("2026-12-17T10:00:00Z") != nil)
        #expect(SupportDates.parse("2026-12-17T10:00:00.123Z") != nil)
        #expect(SupportDates.parse("2026-12-17T07:00:00-03:00") != nil)
        let nanos = try #require(SupportDates.parse("2026-12-18T12:51:42.251809063Z"))
        let plain = try #require(SupportDates.parse("2026-12-18T12:51:42Z"))
        #expect(abs(nanos.timeIntervalSince(plain) - 0.251) < 0.001)
        #expect(SupportDates.parse("tomorrow") == nil)
        #expect(SupportDates.parse(nil) == nil)
    }

    @Test func theFingerprintChangesWithThePurchaser() {
        let a = SupportSessionRequest(deviceID: "d", info: .fixture)
        let b = SupportSessionRequest(deviceID: "d", info: .fixture, purchaserID: "rc-1")
        #expect(a.fingerprint == SupportSessionRequest(deviceID: "d", info: .fixture).fingerprint)
        #expect(a.fingerprint != b.fingerprint)
    }

    @Test func aTicketTitleIsTheFirstLineShortened() {
        #expect(NewTicket.title(from: "The timer stopped\nIt was at 0") == "The timer stopped")
        let long = String(repeating: "word ", count: 40)
        let title = NewTicket.title(from: long)
        #expect(title.count <= 81)
        #expect(title.hasSuffix("…"))
    }

    @Test func imagesAreScaledToTheLongSide() {
        #expect(ImageProcessing.scaledSize(for: CGSize(width: 4032, height: 3024), maxDimension: 2048) == CGSize(width: 2048, height: 1536))
        #expect(ImageProcessing.scaledSize(for: CGSize(width: 1170, height: 2532), maxDimension: 2048) == CGSize(width: 946, height: 2048))
        #expect(ImageProcessing.scaledSize(for: CGSize(width: 800, height: 600), maxDimension: 2048) == CGSize(width: 800, height: 600))
    }

    @Test func aBigPhotoGoesUpAsASmallJPEG() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }())
        let image = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        let data = try #require(ImageProcessing.jpeg(from: image))
        let decoded = try #require(UIImage(data: data))
        #expect(decoded.size.width * decoded.scale == 2048)
        #expect(decoded.size.height * decoded.scale == 1024)
        #expect(data.starts(with: [0xFF, 0xD8]))
    }
}
