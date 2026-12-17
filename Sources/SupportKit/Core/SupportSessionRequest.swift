import Foundation

/// Body of `POST /api/v1/public/sessions`.
struct SupportSessionRequest: Encodable, Equatable, Sendable {
    var deviceID: String
    var locale: String
    var platform = "ios"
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
        case appVersion = "app_version"
        case build
        case osVersion = "os_version"
        case deviceModel = "device_model"
        case purchaserID = "purchaser_id"
        case entitlements
    }
}

/// `201 {"url", "expires_at"}`.
struct SupportSession: Decodable, Equatable, Sendable {
    var url: URL
    var expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case url
        case expiresAt = "expires_at"
    }

    init(url: URL, expiresAt: Date?) {
        self.url = url
        self.expiresAt = expiresAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        url = try container.decode(URL.self, forKey: .url)
        let raw = try container.decodeIfPresent(String.self, forKey: .expiresAt)
        expiresAt = raw.flatMap(Self.parseDate)
    }

    /// RFC 3339 with or without fractional seconds. A date we can't read is not fatal.
    static func parseDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: text) ?? fractional.date(from: text)
    }
}
