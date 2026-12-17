import Foundation
import Testing
@testable import SupportKit

private let sessionJSON = #"{"url":"https://soporte.fichai.com/sso?app=demo&token=spl_TEST","expires_at":"2026-12-17T10:05:00Z"}"#
private let apiBase = URL(string: "https://api.soporte.fichai.com")!

@Suite("Support API client and service", .serialized)
struct NetworkTests {

    init() { MockURLProtocol.reset() }

    private func client() -> SupportAPIClient {
        SupportAPIClient(baseURL: apiBase, publicKey: "spp_TEST", session: MockURLProtocol.makeSession())
    }

    private func service(
        source: SupportService.Source = .anonymous(publicKey: "spp_TEST"),
        purchaserID: String? = nil,
        entitlements: [String]? = nil,
        store: InMemoryDeviceIDStore = InMemoryDeviceIDStore()
    ) -> SupportService {
        SupportService(
            environment: .production,
            source: source,
            purchaserID: purchaserID,
            entitlements: entitlements,
            session: MockURLProtocol.makeSession(),
            identity: DeviceIdentity(store: store),
            deviceInfo: { .fixture }
        )
    }

    private func bodyJSON(of request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Client

    @Test func createSessionPostsTheBodyWithTheBearerKey() async throws {
        MockURLProtocol.handler = { MockURLProtocol.reply(201, sessionJSON, for: $0) }
        let request = SupportSessionRequest(deviceID: "dev-1", info: .fixture, purchaserID: "rc-1")

        let session = try await client().createSession(request)

        #expect(session.url.absoluteString == "https://soporte.fichai.com/sso?app=demo&token=spl_TEST")
        #expect(session.expiresAt != nil)
        let sent = try #require(MockURLProtocol.requests.first)
        #expect(sent.httpMethod == "POST")
        #expect(sent.url?.absoluteString == "https://api.soporte.fichai.com/api/v1/public/sessions")
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer spp_TEST")
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try bodyJSON(of: sent)
        #expect(body["device_id"] as? String == "dev-1")
        #expect(body["purchaser_id"] as? String == "rc-1")
        #expect(body["platform"] as? String == "ios")
    }

    @Test func createSessionToleratesAnUnreadableExpiry() async throws {
        MockURLProtocol.handler = { MockURLProtocol.reply(201, #"{"url":"https://soporte.fichai.com/sso?token=a","expires_at":"soon"}"#, for: $0) }
        let session = try await client().createSession(SupportSessionRequest(deviceID: "d", info: .fixture))
        #expect(session.expiresAt == nil)
    }

    @Test(arguments: [401, 403, 429, 500])
    func createSessionMapsHTTPErrors(status: Int) async {
        MockURLProtocol.handler = { MockURLProtocol.reply(status, #"{"error":"nope"}"#, for: $0) }
        await #expect(throws: SupportError.http(status: status)) {
            try await client().createSession(SupportSessionRequest(deviceID: "d", info: .fixture))
        }
    }

    @Test func createSessionRejectsABodyWithoutUrl() async {
        MockURLProtocol.handler = { MockURLProtocol.reply(201, #"{"ok":true}"#, for: $0) }
        await #expect(throws: SupportError.invalidResponse) {
            try await client().createSession(SupportSessionRequest(deviceID: "d", info: .fixture))
        }
    }

    @Test func transportFailuresKeepTheURLErrorCode() async {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: SupportError.transport(.notConnectedToInternet)) {
            try await client().createSession(SupportSessionRequest(deviceID: "d", info: .fixture))
        }
    }

    @Test func unreadSendsTheDeviceIdAsQuery() async throws {
        MockURLProtocol.handler = { MockURLProtocol.reply(200, #"{"unread":3}"#, for: $0) }
        let count = try await client().unread(deviceID: "5b7a1f0e-1111-4222-8333-944455556666")
        #expect(count == 3)
        let sent = try #require(MockURLProtocol.requests.first)
        #expect(sent.httpMethod == "GET")
        #expect(sent.url?.absoluteString == "https://api.soporte.fichai.com/api/v1/public/unread?device_id=5b7a1f0e-1111-4222-8333-944455556666")
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer spp_TEST")
    }

    @Test func unreadRejectsAMalformedBody() async {
        MockURLProtocol.handler = { MockURLProtocol.reply(200, #"{"unread":"many"}"#, for: $0) }
        await #expect(throws: SupportError.invalidResponse) {
            try await client().unread(deviceID: "d")
        }
    }

    // MARK: Service

    @Test func anonymousServiceSendsTheStoredDeviceIdAndPurchaser() async throws {
        MockURLProtocol.handler = { MockURLProtocol.reply(201, sessionJSON, for: $0) }
        let store = InMemoryDeviceIDStore("5B7A1F0E-1111-4222-8333-944455556666")
        let url = try await service(purchaserID: "rc-9", entitlements: ["premium"], store: store).sessionURL()

        #expect(url.host == "soporte.fichai.com")
        let body = try bodyJSON(of: try #require(MockURLProtocol.requests.first))
        #expect(body["device_id"] as? String == "5B7A1F0E-1111-4222-8333-944455556666")
        #expect(body["locale"] as? String == "es-AR")
        #expect(body["purchaser_id"] as? String == "rc-9")
        #expect(body["entitlements"] as? [String] == ["premium"])
    }

    @Test func aLinkOutsideTheSupportHostIsNeverReturned() async {
        MockURLProtocol.handler = { MockURLProtocol.reply(201, #"{"url":"https://evil.example.com/sso?token=spl_x"}"#, for: $0) }
        await #expect(throws: SupportError.untrustedURL) { try await service().sessionURL() }

        MockURLProtocol.handler = { MockURLProtocol.reply(201, #"{"url":"http://soporte.fichai.com/sso?token=spl_x"}"#, for: $0) }
        await #expect(throws: SupportError.untrustedURL) { try await service().sessionURL() }
    }

    @Test func providerModeUsesTheAppsBackendAndValidatesTheLink() async throws {
        let good = URL(string: "https://soporte.fichai.com/sso?app=wip&token=spl_ok")!
        let url = try await service(source: .provider(url: { good }, unread: nil)).sessionURL()
        #expect(url == good)
        #expect(MockURLProtocol.requests.isEmpty)

        let bad = URL(string: "https://phishing.example.com/sso")!
        await #expect(throws: SupportError.untrustedURL) {
            try await service(source: .provider(url: { bad }, unread: nil)).sessionURL()
        }
    }

    @Test func providerErrorsPropagate() async {
        struct Boom: Error {}
        await #expect(throws: Boom.self) {
            try await service(source: .provider(url: { throw Boom() }, unread: nil)).sessionURL()
        }
    }

    @Test func providerUnreadDefaultsToZero() async throws {
        #expect(try await service(source: .provider(url: { URL(string: "https://soporte.fichai.com")! }, unread: nil)).unreadCount() == 0)
        #expect(try await service(source: .provider(url: { URL(string: "https://soporte.fichai.com")! }, unread: { 4 })).unreadCount() == 4)
    }
}

@Suite("SupportKit entry point", .serialized)
struct EntryPointTests {

    @Test func unreadIsZeroWhenNotConfigured() async {
        SupportKit.reset()
        #expect(!SupportKit.isConfigured)
        #expect(await SupportKit.unreadCount() == 0)
        await #expect(throws: SupportError.notConfigured) { try await SupportKit.sessionURL() }
    }

    @Test func providerConfigurationFeedsTheLinkAndTheBadge() async throws {
        let link = URL(string: "https://soporte.fichai.com/sso?app=wip&token=spl_1")!
        SupportKit.configure(appSlug: "wip", urlProvider: { link }, unreadProvider: { 2 })
        defer { SupportKit.reset() }

        #expect(SupportKit.isConfigured)
        #expect(SupportKit.appSlug == "wip")
        #expect(try await SupportKit.sessionURL() == link)
        #expect(await SupportKit.unreadCount() == 2)
    }

    @Test func aFailingBadgeReadsAsZero() async {
        struct Boom: Error {}
        SupportKit.configure(appSlug: "wip", urlProvider: { URL(string: "https://soporte.fichai.com")! }, unreadProvider: { throw Boom() })
        defer { SupportKit.reset() }
        #expect(await SupportKit.unreadCount() == 0)
    }

    @Test func purchaserIsStoredForAnonymousMode() {
        SupportKit.configure(appSlug: "fasting", publicKey: "spp_TEST")
        defer { SupportKit.reset() }
        SupportKit.setPurchaser(id: "rc-1", entitlements: ["premium"])
        let service = SupportKit.currentService()
        #expect(service?.purchaserID == "rc-1")
        #expect(service?.entitlements == ["premium"])
        SupportKit.setPurchaser(id: nil)
        #expect(SupportKit.currentService()?.purchaserID == nil)
    }
}
