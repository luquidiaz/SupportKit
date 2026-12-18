import Foundation

/// Body of `POST /api/v1/public/sessions`. `client: "native"` asks for a session token instead of a web link.
struct SupportSessionRequest: Encodable, Equatable, Sendable {
    var deviceID: String
    var locale: String
    var platform = "ios"
    var client = "native"
    var appVersion: String
    var build: String
    var osVersion: String
    var deviceModel: String
    var purchaserID: String?
    var entitlements: [String]?

    init(deviceID: String, info: SupportDeviceInfo, purchaserID: String? = nil, entitlements: [String]? = nil) {
        self.deviceID = deviceID
        self.locale = info.locale
        self.appVersion = info.appVersion
        self.build = info.build
        self.osVersion = info.osVersion
        self.deviceModel = info.deviceModel
        self.purchaserID = purchaserID
        self.entitlements = entitlements
    }

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case locale
        case platform
        case client
        case appVersion = "app_version"
        case build
        case osVersion = "os_version"
        case deviceModel = "device_model"
        case purchaserID = "purchaser_id"
        case entitlements
    }

    /// Stable text of the body: a cached session is minted again when it changes (new build, purchaser, language).
    var fingerprint: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? deviceID
    }
}
