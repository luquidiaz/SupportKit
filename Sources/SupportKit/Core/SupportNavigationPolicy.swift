import Foundation

/// What the in-app browser does with a navigation. The widget only ever
/// navigates inside the support host; everything else leaves the app.
enum SupportNavigationPolicy {
    enum Decision: Equatable {
        case allow
        case cancel
        case openExternally(URL)
    }

    static func decide(url: URL?, isMainFrame: Bool, environment: SupportEnvironment) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        switch scheme {
        case "about", "blob":
            return .allow
        case "http", "https":
            if environment.isTrusted(url) { return .allow }
            return isMainFrame ? .openExternally(url) : .cancel
        case "mailto", "tel":
            return isMainFrame ? .openExternally(url) : .cancel
        default:
            return .cancel
        }
    }
}
