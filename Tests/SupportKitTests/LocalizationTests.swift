import Foundation
import Testing
@testable import SupportKit

@Suite("Localization")
struct LocalizationTests {

    static let languages = [
        "en", "es", "es-AR", "es-MX", "pt-BR", "de", "fr", "it", "ja", "ko",
        "zh-Hans", "zh-Hant", "tr", "id", "pl", "vi", "nl", "sv"
    ]
    /// Every key in the catalog (`Localizable.xcstrings`): a new string goes here too.
    static let keys = [
        "action.idea", "action.idea.subtitle", "action.problem", "action.problem.subtitle",
        "action.question", "action.question.subtitle", "banner.replied", "common.done",
        "common.send", "common.you", "composer.camera", "composer.email",
        "composer.email.invalid", "composer.email.placeholder", "composer.error", "composer.footer.device",
        "composer.footer.idea", "composer.photoLibrary", "composer.placeholder.idea", "composer.placeholder.problem",
        "composer.placeholder.question", "composer.removeAttachment", "composer.screenshot", "composer.similar",
        "hub.conversations", "hub.conversations.error", "hub.popular", "hub.preview",
        "hub.resolved", "hub.seeAll", "hub.subtitle", "hub.title",
        "hub.whatsNew", "idea.shippedIn", "idea.vote", "idea.voted",
        "idea.votes", "idea.youVoted", "idea.youVotedShort", "idea.yours",
        "ideas.empty", "ideas.search", "ideas.title", "quick.feedback",
        "status.inProgress", "status.planned", "status.shipped", "status.underReview",
        "support.cancel", "support.close", "support.error.message", "support.error.title",
        "support.loading", "support.ok", "support.retry", "thread.addPhoto",
        "thread.closed", "thread.csat.no", "thread.csat.question", "thread.csat.thanks",
        "thread.csat.yes", "thread.image", "thread.placeholder", "thread.team",
        "thread.today", "thread.yesterday", "unread.count",
        "feedback.heading", "feedback.note", "feedback.note.push", "feedback.placeholder",
        "feedback.subtitle", "feedback.title", "feedbackCard.action", "feedbackCard.dismiss",
        "feedbackCard.subtitle", "feedbackCard.title", "helpful.sent", "reason.broken", "reason.hardToUse", "reason.missingFeature",
        "reason.other", "reason.price", "whatsnew.done", "whatsnew.learnMore",
        "whatsnew.subtitle.one", "whatsnew.subtitle.other", "whatsnew.title", "whatsnew.voters"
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
        #expect(bundle.localizedString(forKey: "composer.footer.idea", value: nil, table: nil).contains("tocá"))
        #expect(bundle.localizedString(forKey: "feedback.title", value: nil, table: nil) == "Contanos más")
        #expect(bundle.localizedString(forKey: "feedbackCard.title", value: nil, table: nil) == "Contanos qué te parece")
    }

    /// App Review 5.6.1: the card is only feedback; it never mentions ratings, reviews or stars.
    @Test(arguments: languages)
    func theHelpfulCardNeverTalksAboutRatings(language: String) throws {
        let path = try #require(
            Bundle.module.path(forResource: language, ofType: "lproj")
                ?? Bundle.module.path(forResource: language.replacingOccurrences(of: "-", with: "_"), ofType: "lproj")
        )
        let bundle = try #require(Bundle(path: path))
        let banned = ["rate", "rating", "review", "star", "reseña", "calific", "estrella", "avalia", "bewert", "note", "étoile",
                      "recensi", "valuta", "stell", "評価", "レビュー", "별점", "리뷰", "评分", "評分", "星", "puan", "ulasan", "ocen",
                      "gwiazd", "đánh giá", "beoordel", "recension", "betyg"]
        for key in ["feedbackCard.title", "feedbackCard.subtitle", "feedbackCard.action", "feedbackCard.dismiss",
                    "feedback.heading", "helpful.sent"] {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil).lowercased()
            for word in banned { #expect(!value.contains(word), "\(language) \(key): \(value)") }
        }
    }

    @Test func votersPluralize() throws {
        #expect(try plural("whatsnew.voters", 1, "en") == "You and 1 other voted")
        #expect(try plural("whatsnew.voters", 212, "en") == "You and 212 others voted")
        #expect(try plural("whatsnew.voters", 5, "pl") == "Ty i jeszcze 5 osób")
    }

    private func plural(_ key: String, _ count: Int, _ language: String) throws -> String {
        let path = try #require(
            Bundle.module.path(forResource: language, ofType: "lproj")
                ?? Bundle.module.path(forResource: language.replacingOccurrences(of: "-", with: "_"), ofType: "lproj")
        )
        let format = try #require(Bundle(path: path)).localizedString(forKey: key, value: nil, table: nil)
        return String(format: format, locale: Locale(identifier: language), count)
    }

    @Test func pluralsFollowTheLanguage() throws {
        #expect(try plural("idea.votes", 1, "en") == "1 vote")
        #expect(try plural("idea.votes", 41, "en") == "41 votes")
        #expect(try plural("hub.resolved", 3, "es-AR").hasPrefix("3 "))
        #expect(try plural("idea.votes", 3, "pl") == "3 głosy")
        #expect(try plural("idea.votes", 5, "pl") == "5 głosów")
    }

    @Test func formatsKeepTheirArguments() throws {
        for language in Self.languages {
            let path = try #require(
                Bundle.module.path(forResource: language, ofType: "lproj")
                    ?? Bundle.module.path(forResource: language.replacingOccurrences(of: "-", with: "_"), ofType: "lproj")
            )
            let bundle = try #require(Bundle(path: path))
            let value = bundle.localizedString(forKey: "banner.replied", value: nil, table: nil)
            #expect(value.contains("%@") || value.contains("%1$@"), "\(language)")
        }
    }
}
