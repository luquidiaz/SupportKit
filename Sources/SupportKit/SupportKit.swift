import Foundation
import os

/// Entry point. Configure once at launch, then present support with
/// `.supportSheet(isPresented:)`, `SupportButton` or `SupportRow`.
///
/// Two modes:
/// - **Anonymous** (apps without accounts): `configure(appSlug:publicKey:)`. The package asks
///   the support API for the link with the app's public key and an anonymous device id.
/// - **Account** (apps with a backend): `configure(appSlug:urlProvider:)`. The app asks its
///   own backend for the link.
public enum SupportKit {
    public static let version = "0.1.0"

    struct State: Sendable {
        var appSlug: String
        var environment: SupportEnvironment
        var source: SupportService.Source
        var purchaserID: String?
        var entitlements: [String]?
    }

    private static let state = OSAllocatedUnfairLock<State?>(initialState: nil)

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
        state.withLock {
            $0 = State(
                appSlug: appSlug,
                environment: environment,
                source: .anonymous(publicKey: publicKey),
                purchaserID: purchaserID,
                entitlements: entitlements
            )
        }
    }

    /// Account mode. `urlProvider` asks the app's backend for a fresh single-use support link
    /// (it runs every time support opens). `unreadProvider` is optional and feeds `unreadCount()`.
    public static func configure(
        appSlug: String,
        urlProvider: @escaping @Sendable () async throws -> URL,
        unreadProvider: (@Sendable () async throws -> Int)? = nil,
        environment: SupportEnvironment = .production
    ) {
        state.withLock {
            $0 = State(
                appSlug: appSlug,
                environment: environment,
                source: .provider(url: urlProvider, unread: unreadProvider),
                purchaserID: nil,
                entitlements: nil
            )
        }
    }

    /// Anonymous mode: who is paying. Call again when RevenueCat answers or the status changes.
    /// Pass `nil` to clear. The package does not import RevenueCat.
    public static func setPurchaser(id: String?, entitlements: [String]? = nil) {
        state.withLock {
            $0?.purchaserID = id
            $0?.entitlements = entitlements
        }
    }

    public static var isConfigured: Bool { state.withLock { $0 != nil } }

    public static var appSlug: String? { state.withLock { $0?.appSlug } }

    // MARK: Unread

    /// Replies from the team the person hasn't seen, for a badge. Never throws:
    /// offline, not configured or a server error all read as `0`.
    public static func unreadCount() async -> Int {
        guard let service = currentService() else { return 0 }
        return max(0, (try? await service.unreadCount()) ?? 0)
    }

    // MARK: Internal

    static var environment: SupportEnvironment { state.withLock { $0?.environment ?? .production } }

    static func currentService() -> SupportService? {
        state.withLock { current in
            current.map {
                SupportService(
                    environment: $0.environment,
                    source: $0.source,
                    purchaserID: $0.purchaserID,
                    entitlements: $0.entitlements
                )
            }
        }
    }

    static func sessionURL() async throws -> URL {
        guard let service = currentService() else { throw SupportError.notConfigured }
        return try await service.sessionURL()
    }

    static func reset() {
        state.withLock { $0 = nil }
    }
}
