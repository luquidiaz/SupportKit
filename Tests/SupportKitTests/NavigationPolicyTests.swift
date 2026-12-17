import Foundation
import Testing
@testable import SupportKit

@Suite("Navigation policy")
struct NavigationPolicyTests {
    private let env = SupportEnvironment.production

    private func decide(_ text: String?, main: Bool = true) -> SupportNavigationPolicy.Decision {
        SupportNavigationPolicy.decide(url: text.flatMap(URL.init(string:)), isMainFrame: main, environment: env)
    }

    @Test func allowsTheSupportHost() {
        #expect(decide("https://soporte.fichai.com/w") == .allow)
        #expect(decide("https://SOPORTE.fichai.com/w/tickets/1") == .allow)
        #expect(decide("https://soporte.fichai.com/sso?app=a&token=spl_x") == .allow)
        #expect(decide("about:blank") == .allow)
    }

    @Test func sendsOtherWebLinksToSafari() {
        let url = URL(string: "https://www.apple.com/legal")!
        #expect(decide(url.absoluteString) == .openExternally(url))
        let lookalike = URL(string: "https://soporte.fichai.com.evil.io/w")!
        #expect(decide(lookalike.absoluteString) == .openExternally(lookalike))
        let plain = URL(string: "http://soporte.fichai.com/w")!
        #expect(decide(plain.absoluteString) == .openExternally(plain))
    }

    @Test func sendsMailAndPhoneOutside() {
        let mail = URL(string: "mailto:hola@example.com")!
        #expect(decide(mail.absoluteString) == .openExternally(mail))
        let tel = URL(string: "tel:+5491100000000")!
        #expect(decide(tel.absoluteString) == .openExternally(tel))
    }

    @Test func subframesNeverLeaveTheSupportHost() {
        #expect(decide("https://ads.example.com/frame", main: false) == .cancel)
        #expect(decide("mailto:a@b.c", main: false) == .cancel)
        #expect(decide("https://soporte.fichai.com/embed", main: false) == .allow)
    }

    @Test func cancelsUnknownSchemesAndMissingURLs() {
        #expect(decide("javascript:alert(1)") == .cancel)
        #expect(decide("file:///etc/hosts") == .cancel)
        #expect(decide("myapp://open") == .cancel)
        #expect(decide(nil) == .cancel)
    }

    @Test func environmentTrustsOnlyHttpsOnItsHost() {
        #expect(env.isTrusted(URL(string: "https://soporte.fichai.com/sso")!))
        #expect(!env.isTrusted(URL(string: "http://soporte.fichai.com/sso")!))
        #expect(!env.isTrusted(URL(string: "https://api.soporte.fichai.com/sso")!))
        let local = SupportEnvironment(apiBaseURL: URL(string: "http://localhost:8080")!, webHost: "localhost")
        #expect(local.isTrusted(URL(string: "http://localhost:3000/sso")!))
    }
}
