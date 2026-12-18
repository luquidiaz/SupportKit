import Foundation
import os

/// A support session (`sps_…`; native anonymous ones last 30 days, then a 401 mints the next).
struct StoredSession: Codable, Equatable, Sendable {
    var token: String
    var expiresAt: Date?
    /// Body the session was minted with (anonymous mode): a different body mints a new one.
    var fingerprint: String?
}

/// Where the anonymous session lives between launches. The Keychain in production.
protocol SessionStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession)
    func clear()
}

/// This device only: a restored backup on another phone mints its own session.
struct KeychainSessionStore: SessionStore {
    var item: KeychainItem

    init(appSlug: String) {
        item = KeychainItem(service: "SupportKit", account: "session.\(appSlug)", thisDeviceOnly: true)
    }

    func load() -> StoredSession? {
        item.load().flatMap { try? JSONDecoder().decode(StoredSession.self, from: $0) }
    }

    func save(_ session: StoredSession) {
        if let data = try? JSONEncoder().encode(session) { item.save(data) }
    }

    func clear() { item.delete() }
}

final class InMemorySessionStore: SessionStore {
    private let value = OSAllocatedUnfairLock<StoredSession?>(initialState: nil)

    init(_ session: StoredSession? = nil) {
        value.withLock { $0 = session }
    }

    func load() -> StoredSession? { value.withLock { $0 } }
    func save(_ session: StoredSession) { value.withLock { $0 = session } }
    func clear() { value.withLock { $0 = nil } }
}

/// Gets and keeps the bearer every call uses. One mint at a time; a 401 drops it and the next call mints again.
actor SessionAuthenticator {
    enum Source: Sendable {
        /// Apps without accounts: `POST /public/sessions` with the `spp_` key.
        case anonymous(publicKey: String, body: @Sendable () -> SupportSessionRequest)
        /// Apps with accounts whose backend mints the session token itself.
        case token(@Sendable () async throws -> String)
        /// Apps with accounts whose backend hands over a single-use link (0.1 contract): it is exchanged here.
        case link(@Sendable () async throws -> URL)
    }

    private let source: Source
    private let transport: HTTPTransport
    private let environment: SupportEnvironment
    private let store: any SessionStore
    private let now: @Sendable () -> Date
    private var current: StoredSession?
    private var minting: Task<StoredSession, Error>?

    init(
        source: Source,
        transport: HTTPTransport,
        environment: SupportEnvironment,
        store: any SessionStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.transport = transport
        self.environment = environment
        self.store = store
        self.now = now
    }

    func token() async throws -> String {
        let fingerprint = currentFingerprint()
        if let session = current ?? store.load(), isUsable(session, fingerprint: fingerprint) {
            current = session
            return session.token
        }
        if let minting {
            return try await minting.value.token
        }
        let task = Task { try await self.mint(fingerprint: fingerprint) }
        minting = task
        defer { minting = nil }
        let session = try await task.value
        current = session
        store.save(session)
        return session.token
    }

    /// The server said 401 for this token: forget it (unless another call already replaced it).
    func invalidate(_ token: String) {
        guard current?.token == token || store.load()?.token == token else { return }
        current = nil
        store.clear()
    }

    private func currentFingerprint() -> String? {
        if case .anonymous(_, let body) = source { return body().fingerprint }
        return nil
    }

    private func isUsable(_ session: StoredSession, fingerprint: String?) -> Bool {
        guard !session.token.isEmpty, session.fingerprint == fingerprint else { return false }
        guard let expiresAt = session.expiresAt else { return true }
        return expiresAt.timeIntervalSince(now()) > 5 * 60
    }

    private func mint(fingerprint: String?) async throws -> StoredSession {
        switch source {
        case .anonymous(let publicKey, let body):
            let request = try transport.request("POST", "api/v1/public/sessions", json: body(), bearer: publicKey)
            let reply = try HTTPTransport.decode(SessionDTO.self, from: try await transport.send(request))
            if let token = reply.sessionToken, !token.isEmpty {
                return StoredSession(token: token, expiresAt: reply.expiresAt?.date, fingerprint: fingerprint)
            }
            // A server that still answers with the web link: exchange it like the widget does.
            guard let link = reply.url.flatMap(URL.init(string:)) else { throw SupportError.invalidResponse }
            var session = try await exchange(link)
            session.fingerprint = fingerprint
            return session
        case .token(let provider):
            let token = try await provider()
            guard !token.isEmpty else { throw SupportError.invalidResponse }
            return StoredSession(token: token, expiresAt: nil, fingerprint: nil)
        case .link(let provider):
            return try await exchange(try await provider())
        }
    }

    private func exchange(_ link: URL) async throws -> StoredSession {
        guard environment.isTrusted(link) else { throw SupportError.untrustedURL }
        let token = URLComponents(url: link, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "token" })?.value
        guard let token, !token.isEmpty else { throw SupportError.invalidResponse }
        let request = try transport.request("POST", "api/v1/sessions/exchange", json: ExchangeBody(token: token), bearer: nil)
        let reply = try HTTPTransport.decode(SessionDTO.self, from: try await transport.send(request))
        guard let session = reply.sessionToken, !session.isEmpty else { throw SupportError.invalidResponse }
        return StoredSession(token: session, expiresAt: reply.expiresAt?.date, fingerprint: nil)
    }
}
