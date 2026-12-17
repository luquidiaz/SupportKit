import Foundation

/// Package strings, from `Resources/Localizable.xcstrings`
/// (en, es, es-AR, es-MX, pt-BR, de, fr, it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv).
enum L10n {
    static var title: String {
        String(localized: "support.title", defaultValue: "Help & Support", bundle: .module, comment: "Title of the support screen and label of the settings row")
    }

    static var loading: String {
        String(localized: "support.loading", defaultValue: "Opening support…", bundle: .module, comment: "Shown while the support page is opening")
    }

    static var errorTitle: String {
        String(localized: "support.error.title", defaultValue: "Couldn’t open support", bundle: .module, comment: "Heading when the support page could not be opened")
    }

    static var errorMessage: String {
        String(localized: "support.error.message", defaultValue: "Check your connection and try again.", bundle: .module, comment: "Hint under the error heading")
    }

    static var retry: String {
        String(localized: "support.retry", defaultValue: "Try again", bundle: .module, comment: "Button that tries to open support again")
    }

    static var close: String {
        String(localized: "support.close", defaultValue: "Close", bundle: .module, comment: "VoiceOver label of the X that closes support")
    }
}

extension L10n {
    static var ok: String {
        String(localized: "support.ok", defaultValue: "OK", bundle: .module, comment: "Button that dismisses a message from the support page")
    }

    static var cancel: String {
        String(localized: "support.cancel", defaultValue: "Cancel", bundle: .module, comment: "Button that cancels a question from the support page")
    }
}
