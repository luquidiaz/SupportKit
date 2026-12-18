import Foundation

/// Package strings, from `Resources/Localizable.xcstrings`
/// (en, es, es-AR, es-MX, pt-BR, de, fr, it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv).
/// The English text here is the fallback; translations live only in the catalog.
enum L10n {
    static func text(_ key: String, _ english: String) -> String {
        Bundle.module.localizedString(forKey: key, value: english, table: nil)
    }

    static func format(_ key: String, _ english: String, _ arguments: any CVarArg...) -> String {
        String(format: text(key, english), locale: Locale.current, arguments: arguments)
    }

    /// Plural-aware (`%lld` with plural variations in the catalog).
    static func count(_ key: String, _ english: String, _ value: Int) -> String {
        String.localizedStringWithFormat(text(key, english), value)
    }

    // MARK: Common

    static var close: String { text("support.close", "Close") }
    static var cancel: String { text("support.cancel", "Cancel") }
    static var ok: String { text("support.ok", "OK") }
    static var retry: String { text("support.retry", "Try again") }
    static var loading: String { text("support.loading", "Opening support…") }
    static var errorTitle: String { text("support.error.title", "Couldn’t open support") }
    static var errorMessage: String { text("support.error.message", "Check your connection and try again.") }
    static var done: String { text("common.done", "Done") }
    static var send: String { text("common.send", "Send") }
    static var you: String { text("common.you", "You") }

    // MARK: Hub

    static var hubTitle: String { text("hub.title", "Help & Feedback") }
    static var hubSubtitle: String { text("hub.subtitle", "We read every message. Replies show up here.") }
    static var conversations: String { text("hub.conversations", "Your conversations") }
    static var conversationsError: String { text("hub.conversations.error", "Couldn’t load your conversations.") }
    static func resolved(_ count: Int) -> String { L10n.count("hub.resolved", "%lld resolved", count) }
    static func preview(author: String, message: String) -> String { format("hub.preview", "%1$@: %2$@", author, message) }
    static var popularIdeas: String { text("hub.popular", "Popular ideas") }
    static var seeAll: String { text("hub.seeAll", "See all") }
    static func whatsNew(_ app: String) -> String { format("hub.whatsNew", "New in %@", app) }

    static func title(_ kind: TicketKind) -> String {
        switch kind {
        case .problem: text("action.problem", "Report a problem")
        case .idea: text("action.idea", "Suggest a feature")
        case .question: text("action.question", "Ask a question")
        }
    }

    static func subtitle(_ kind: TicketKind) -> String {
        switch kind {
        case .problem: text("action.problem.subtitle", "Something isn’t working")
        case .idea: text("action.idea.subtitle", "Or vote for someone else’s idea")
        case .question: text("action.question.subtitle", "Account, Premium or how something works")
        }
    }

    // MARK: Ideas

    static var ideasTitle: String { text("ideas.title", "Ideas") }
    static var ideasSearch: String { text("ideas.search", "Search ideas") }
    static var ideasEmpty: String { text("ideas.empty", "No ideas yet. Be the first to suggest one.") }
    static func votes(_ count: Int) -> String { L10n.count("idea.votes", "%lld votes", count) }
    static var vote: String { text("idea.vote", "Vote") }
    static var voted: String { text("idea.voted", "Voted") }
    static var yourIdea: String { text("idea.yours", "Your idea") }
    static var youVoted: String { text("idea.youVotedShort", "You voted") }
    static var youVotedForThis: String { text("idea.youVoted", "You voted for this") }
    static func shippedIn(_ version: String) -> String { format("idea.shippedIn", "Shipped in %@", version) }

    static func status(_ status: IdeaStatus) -> String {
        switch status {
        case .inProgress: text("status.inProgress", "In progress")
        case .planned: text("status.planned", "Planned")
        case .underReview: text("status.underReview", "Under review")
        case .shipped: text("status.shipped", "Shipped")
        }
    }

    // MARK: Composer

    static func placeholder(_ kind: TicketKind) -> String {
        switch kind {
        case .problem: text("composer.placeholder.problem", "What happened? What did you expect instead?")
        case .idea: text("composer.placeholder.idea", "What would you like the app to do?")
        case .question: text("composer.placeholder.question", "How can we help?")
        }
    }

    static var addScreenshot: String { text("composer.screenshot", "Add a screenshot") }
    static var photoLibrary: String { text("composer.photoLibrary", "Photo Library") }
    static var takePhoto: String { text("composer.camera", "Take Photo") }
    static var removeAttachment: String { text("composer.removeAttachment", "Remove attachment") }
    static var emailLabel: String { text("composer.email", "Email for updates") }
    static var emailPlaceholder: String { text("composer.email.placeholder", "Optional") }
    static var emailInvalid: String { text("composer.email.invalid", "Check the email address.") }
    static var deviceFooter: String {
        text("composer.footer.device", "We attach the app version, iPhone model and iOS version — nothing else.")
    }
    static var similarHeader: String { text("composer.similar", "Is it one of these?") }
    static var ideaFooter: String {
        text("composer.footer.idea", "Voting tells us what to build first. If yours is new, just tap Send.")
    }
    static var sendError: String { text("composer.error", "Couldn’t send it. Check your connection and try again.") }

    // MARK: Thread

    static func teamLabel(name: String, app: String) -> String { format("thread.team", "%1$@ · %2$@ team", name, app) }
    static var messagePlaceholder: String { text("thread.placeholder", "Message") }
    static var addPhoto: String { text("thread.addPhoto", "Add a photo") }
    static var csatQuestion: String { text("thread.csat.question", "Did this solve it?") }
    static var csatYes: String { text("thread.csat.yes", "Yes, thanks") }
    static var csatNo: String { text("thread.csat.no", "Not yet") }
    static var csatThanks: String { text("thread.csat.thanks", "Thanks for letting us know.") }
    static var threadClosed: String { text("thread.closed", "This conversation is closed.") }
    static var today: String { text("thread.today", "Today") }
    static var yesterday: String { text("thread.yesterday", "Yesterday") }
    static var image: String { text("thread.image", "Image") }

    // MARK: Fast access

    static func replied(author: String, preview: String) -> String { format("banner.replied", "%1$@ replied: %2$@", author, preview) }
    static var sendFeedback: String { text("quick.feedback", "Send feedback") }
    static func unread(_ count: Int) -> String { L10n.count("unread.count", "%lld unread", count) }

    // MARK: What's new

    static var whatsNewTitle: String { text("whatsnew.title", "You asked, we built it") }
    static func whatsNewSubtitle(app: String, version: String, count: Int) -> String {
        count == 1
            ? format("whatsnew.subtitle.one", "%1$@ %2$@ includes an idea you voted for.", app, version)
            : format("whatsnew.subtitle.other", "%1$@ %2$@ includes ideas you voted for.", app, version)
    }
    /// "You and 212 others voted"; with nobody else, "You voted".
    static func youAndOthers(_ others: Int) -> String {
        others > 0 ? L10n.count("whatsnew.voters", "You and %lld others voted", others) : youVoted
    }
    static var whatsNewDone: String { text("whatsnew.done", "Got it") }
    static var whatsNewLearnMore: String { text("whatsnew.learnMore", "Learn more") }

    // MARK: Is it helping?

    static func helpfulTitle(_ app: String) -> String { format("helpful.title", "Is %@ helping you?", app) }
    static var helpfulSubtitle: String { text("helpful.subtitle", "One tap. It helps us make it better.") }
    static var helpfulYes: String { text("helpful.yes", "Yes, a lot") }
    static var helpfulNo: String { text("helpful.no", "Not really") }
    static var helpfulLater: String { text("helpful.later", "Ask me later") }
    static var helpfulThanks: String { text("helpful.thanks", "Thanks! That means a lot.") }
    static var helpfulSent: String { text("helpful.sent", "Thanks for telling us. A person will read it.") }

    static var feedbackTitle: String { text("feedback.title", "Tell us more") }
    static var feedbackHeading: String { text("feedback.heading", "Sorry it’s not there yet") }
    static func feedbackSubtitle(_ app: String) -> String {
        format("feedback.subtitle", "What would make %@ better for you? A person reads every message.", app)
    }
    static var feedbackPlaceholder: String { text("feedback.placeholder", "Tell us in your own words") }
    static var feedbackNote: String { text("feedback.note", "The reply arrives in Help & Feedback.") }
    static var feedbackNotePush: String { text("feedback.note.push", "The reply arrives in Help & Feedback. We’ll notify you.") }

    static func reason(_ reason: SupportFeedbackReason) -> String {
        switch reason {
        case .missingFeature: text("reason.missingFeature", "Missing a feature")
        case .somethingBroken: text("reason.broken", "Something’s broken")
        case .tooExpensive: text("reason.price", "Too expensive")
        case .hardToUse: text("reason.hardToUse", "Hard to use")
        case .other: text("reason.other", "Other")
        }
    }
}
