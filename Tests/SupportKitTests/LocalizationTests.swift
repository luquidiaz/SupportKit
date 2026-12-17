import Foundation
import Testing
@testable import SupportKit

@Suite("Localization")
struct LocalizationTests {

    static let languages = [
        "en", "es", "es-AR", "es-MX", "pt-BR", "de", "fr", "it", "ja", "ko",
        "zh-Hans", "zh-Hant", "tr", "id", "pl", "vi", "nl", "sv"
    ]
    static let keys = [
        "support.title", "support.loading", "support.error.title", "support.error.message",
        "support.retry", "support.close", "support.ok", "support.cancel"
    ]

    @Test(arguments: languages)
    func everyPackageStringIsTranslated(language: String) throws {
        let path = try #require(
            Bundle.module.path(forResource: language, ofType: "lproj")
                ?? Bundle.module.path(forResource: language.replacingOccurrences(of: "-", with: "_"), ofType: "lproj"),
            "missing \(language).lproj"
        )
        let bundle = try #require(Bundle(path: path))
        for key in Self.keys {
            let value = bundle.localizedString(forKey: key, value: "__missing__", table: nil)
            #expect(value != "__missing__" && value != key, "\(language): \(key)")
        }
    }

    @Test func rioplatenseUsesVoseo() throws {
        let path = try #require(Bundle.module.path(forResource: "es-AR", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        #expect(bundle.localizedString(forKey: "support.error.message", value: nil, table: nil).contains("Revisá"))
    }
}
