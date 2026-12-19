import Foundation
import os
import SwiftUI

/// Entry point. Configure once at launch, then open support from a Settings row (`SupportRow`),
/// a toolbar button (`SupportToolbarButton`), a sheet (`.supportSheet(item:)`), the shake gesture,
/// a reply banner, Home Screen quick actions or `SupportKit.present(_:)`.
///
/// Two modes:
/// - **Anonymous** (apps without accounts): `configure(appSlug:publicKey:)`. The package opens a
///   session with the app's public key and an anonymous device id kept in the Keychain.
/// - **Accounts** (apps with a backend): `configure(appSlug:sessionTokenProvider:)`, or the 0.1
///   `configure(appSlug:urlProvider:)`, whose single-use link is exchanged for a session.
public enum SupportKit {
    public static let version = "0.3.2"

    struct State: Sendable {
        var appSlug: String
        var environment: SupportEnvironment
        var backend: any SupportBackend
        var isAnonymous: Bool
        var purchaserID: String?
        var entitlements: [String]?
        var unreadProvider: (@Sendable () async throws -> Int)?
    }

    private static let state = OSAllocatedUnfairLock<State?>(initialState: nil)
    private static let tintColor = OSAllocatedUnfairLock<Color?>(initialState: nil)

    // MARK: Configuration

    /// Anonymous mode. `publicKey` is the app's `spp_…` key: it is meant to ship in the binary.
    /// `purchaserID` (RevenueCat's appUserID) and `entitlements` are optional and can be set
    /// later with `setPurchaser(id:entitlements:)`.
    public static func configure(
        appSlug: String,
        publicKey: String,
        purchaserID: String? = nil,
        entitlements: [String]? = nil,
        environment: SupportEnvironment = .production
    ) {
        configure(
            appSlug: appSlug,
            environment: environment,
            isAnonymous: true,
            purchaserID: purchaserID,
            entitlements: entitlements,
            unreadProvider: nil,
            store: KeychainSessionStore(appSlug: appSlug),
            source: .anonymous(publicKey: publicKey, body: { anonymousSessionBody() })
        )
    }

    /// Accounts mode. `sessionTokenProvider` asks the app's backend for a support session token
    /// (`sps_…`) for the signed-in person. It runs when there is no session yet and after a 401;
    /// the token is kept in memory only. `unreadProvider` is optional: without it the badge asks the API.
    public static func configure(
        appSlug: String,
        sessionTokenProvider: @escaping @Sendable () async throws -> String,
        unreadProvider: (@Sendable () async throws -> Int)? = nil,
        environment: SupportEnvironment = .production
    ) {
        configure(
            appSlug: appSlug,
            environment: environment,
            isAnonymous: false,
            purchaserID: nil,
            entitlements: nil,
            unreadProvider: unreadProvider,
            store: InMemorySessionStore(),
            source: .token(sessionTokenProvider)
        )
    }

    /// Accounts mode, 0.1 contract: `urlProvider` returns the single-use link
    /// (`https://soporte.fichai.com/sso?app=…&token=spl_…`) and the package exchanges it for a session.
    /// Prefer `configure(appSlug:sessionTokenProvider:)` once the app's backend can mint sessions.
    public static func configure(
        appSlug: String,
        urlProvider: @escaping @Sendable () async throws -> URL,
        unreadProvider: (@Sendable () async throws -> Int)? = nil,
        environment: SupportEnvironment = .production
    ) {
        configure(
            appSlug: appSlug,
            environment: environment,
            isAnonymous: false,
            purchaserID: nil,
            entitlements: nil,
            unreadProvider: unreadProvider,
            store: InMemorySessionStore(),
            source: .link(urlProvider)
        )
    }

    /// Anonymous mode: who is paying. Call again when RevenueCat answers or the status changes.
    /// Pass `nil` to clear. The next call opens a new session so new tickets carry it.
    public static func setPurchaser(id: String?, entitlements: [String]? = nil) {
        state.withLock {
            $0?.purchaserID = id
            $0?.entitlements = entitlements
        }
    }

    /// The color of buttons, unread dots and your own bubbles. By default the package follows the
    /// app's `AccentColor` (and `.tint` set above a `.supportSheet`); set it when the app tints in
    /// code, so screens opened by `present(_:)`, the shake gesture or quick actions match.
    public static var tint: Color? {
        get { tintColor.withLock { $0 } }
        set { tintColor.withLock { $0 = newValue } }
    }

    public static var isConfigured: Bool { state.withLock { $0 != nil } }

    public static var appSlug: String? { state.withLock { $0?.appSlug } }

    // MARK: Unread

    /// What a badge shows: replies from the team you haven't read plus shipped ideas you voted for
    /// and haven't seen. Never throws: offline, not configured or a server error read as `0`.
    public static func unreadCount() async -> Int {
        await SupportCenter.shared.refresh(force: true).total
    }

    // MARK: Internal

    static func configure(
        appSlug: String,
        environment: SupportEnvironment,
        isAnonymous: Bool,
        purchaserID: String?,
        entitlements: [String]?,
        unreadProvider: (@Sendable () async throws -> Int)?,
        store: any SessionStore,
        source: SessionAuthenticator.Source,
        session: URLSession = .shared
    ) {
        let transport = HTTPTransport(
            baseURL: environment.apiBaseURL,
            session: session,
            userAgent: "SupportKit/\(version) (\(appSlug))"
        )
        let auth = SessionAuthenticator(source: source, transport: transport, environment: environment, store: store)
        install(State(
            appSlug: appSlug,
            environment: environment,
            backend: SupportAPI(transport: transport, auth: auth),
            isAnonymous: isAnonymous,
            purchaserID: purchaserID,
            entitlements: entitlements,
            unreadProvider: unreadProvider
        ))
    }

    static func install(_ new: State) {
        state.withLock { $0 = new }
        HelpfulPromptStore().noteSession()
        Task { @MainActor in SupportCenter.shared.reset() }
    }

    static var backend: (any SupportBackend)? { state.withLock { $0?.backend } }

    static var unreadProvider: (@Sendable () async throws -> Int)? { state.withLock { $0?.unreadProvider } }

    static var context: SupportContext {
        SupportContext.current(isAnonymous: state.withLock { $0?.isAnonymous ?? true })
    }

    static func anonymousSessionBody(
        identity: DeviceIdentity = .shared,
        info: SupportDeviceInfo = .current()
    ) -> SupportSessionRequest {
        let (purchaser, entitlements) = state.withLock { ($0?.purchaserID, $0?.entitlements) }
        return SupportSessionRequest(deviceID: identity.deviceID(), info: info, purchaserID: purchaser, entitlements: entitlements)
    }

    static func reset() {
        state.withLock { $0 = nil }
    }
}

/// What the screens show about the host app.
struct SupportContext: Equatable, Sendable {
    var appName: String
    var version: String
    var build: String
    var isAnonymous: Bool

    static func current(isAnonymous: Bool, bundle: Bundle = .main) -> SupportContext {
        let info = bundle.infoDictionary ?? [:]
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? ""
        return SupportContext(
            appName: name,
            version: info["CFBundleShortVersionString"] as? String ?? "",
            build: info["CFBundleVersion"] as? String ?? "",
            isAnonymous: isAnonymous
        )
    }

    var footer: String {
        var text = appName
        if !version.isEmpty { text += " \(version)" }
        if !build.isEmpty { text += " (\(build))" }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
