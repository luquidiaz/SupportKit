import Foundation

/// Where the support service lives. Apps use `.production`; the other
/// initializer exists for staging and for tests.
public struct SupportEnvironment: Sendable, Equatable {
    /// Base URL of the API (the package calls `/api/v1/...` under it).
    public var apiBaseURL: URL
    /// Host of the single-use links an account backend may hand over (`/sso?token=spl_…`).
    public var webHost: String

    public init(apiBaseURL: URL, webHost: String) {
        self.apiBaseURL = apiBaseURL
        self.webHost = webHost
    }

    public static let production = SupportEnvironment(
        apiBaseURL: URL(string: "https://api.soporte.fichai.com")!,
        webHost: "soporte.fichai.com"
    )

    /// A link the package may take a token from: `https` on `webHost` (plain `http` only for `localhost`).
    func isTrusted(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), host == webHost.lowercased() else { return false }
        switch url.scheme?.lowercased() {
        case "https": return true
        case "http": return host == "localhost" || host == "127.0.0.1"
        default: return false
        }
    }
}
