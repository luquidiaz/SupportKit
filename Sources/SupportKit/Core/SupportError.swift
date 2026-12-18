import Foundation

public enum SupportError: Error, Equatable, Sendable {
    /// `SupportKit.configure` was never called.
    case notConfigured
    /// The server answered with something that isn't the documented contract.
    case invalidResponse
    /// The server answered with a non-2xx status.
    case http(status: Int)
    /// A link points outside the support host, so its token is never used.
    case untrustedURL
    /// The request never got an answer (offline, timeout, TLS...).
    case transport(URLError.Code)
}

extension SupportError {
    /// The feature is not there for this session (no scope yet, or an older server): hide it instead of failing.
    var isUnavailable: Bool {
        if case .http(let status) = self { return status == 403 || status == 404 || status == 501 }
        return false
    }
}

extension Error {
    var supportUnavailable: Bool { (self as? SupportError)?.isUnavailable ?? false }
}
