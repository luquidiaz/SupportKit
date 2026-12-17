import Foundation

public enum SupportError: Error, Equatable, Sendable {
    /// `SupportKit.configure` was never called.
    case notConfigured
    /// The server answered with something that isn't the documented contract.
    case invalidResponse
    /// The server answered with a non-2xx status.
    case http(status: Int)
    /// The link points outside the support host, so it is never loaded.
    case untrustedURL
    /// The request never got an answer (offline, timeout, TLS...).
    case transport(URLError.Code)
}
