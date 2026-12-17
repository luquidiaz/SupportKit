import Foundation

/// The logic behind `SupportKit`, with every dependency injectable.
struct SupportService: Sendable {
    enum Source: Sendable {
        case anonymous(publicKey: String)
        case provider(url: @Sendable () async throws -> URL, unread: (@Sendable () async throws -> Int)?)
    }

    var environment: SupportEnvironment
    var source: Source
    var purchaserID: String?
    var entitlements: [String]?
    var session: URLSession = .shared
    var identity: DeviceIdentity = .shared
    var deviceInfo: @Sendable () -> SupportDeviceInfo = { .current() }

    /// A fresh single-use link to the widget. Never cached: ask again every time it opens.
    func sessionURL() async throws -> URL {
        let url: URL
        switch source {
        case .anonymous(let publicKey):
            let request = SupportSessionRequest(
                deviceID: identity.deviceID(),
                info: deviceInfo(),
                purchaserID: purchaserID,
                entitlements: entitlements
            )
            url = try await client(publicKey).createSession(request).url
        case .provider(let provider, _):
            url = try await provider()
        }
        guard environment.isTrusted(url) else { throw SupportError.untrustedURL }
        return url
    }

    func unreadCount() async throws -> Int {
        switch source {
        case .anonymous(let publicKey):
            return try await client(publicKey).unread(deviceID: identity.deviceID())
        case .provider(_, let unread):
            return try await unread?() ?? 0
        }
    }

    private func client(_ publicKey: String) -> SupportAPIClient {
        SupportAPIClient(baseURL: environment.apiBaseURL, publicKey: publicKey, session: session)
    }
}
