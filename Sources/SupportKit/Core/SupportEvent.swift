import Foundation
import os

/// Something the package did that an app may want in its analytics. Set `SupportKit.onEvent`.
public enum SupportEvent: Equatable, Sendable {
    /// The system asked for notification permission after a ticket or a vote.
    case pushPermission(granted: Bool)
    /// The person tapped a support notification. `kind` is `ticket_reply` or `idea_launched`.
    case pushOpened(kind: String)
    /// The "You asked, we built it" sheet appeared with this many ideas.
    case whatsNewShown(count: Int)
    /// The "Tell us what you think" card appeared.
    case helpfulCardShown
    /// The person tapped the card: `.feedback` opened the form, `.later` dismissed it.
    case helpfulCardAnswered(SupportHelpfulAnswer)
    /// `recordSuccessMoment()` met the rules and the package asked Apple for the App Store review
    /// prompt (iOS decides whether it shows). Since 0.3.1 it has nothing to do with the card.
    case reviewRequested
    /// The feedback from the card was sent as a ticket.
    case helpfulFeedbackSent(reason: SupportFeedbackReason?)

    /// A snake_case name for analytics (`support_push_permission`, …).
    public var name: String {
        switch self {
        case .pushPermission: "support_push_permission"
        case .pushOpened: "support_push_opened"
        case .whatsNewShown: "support_whats_new_shown"
        case .helpfulCardShown: "support_helpful_shown"
        case .helpfulCardAnswered: "support_helpful_answered"
        case .reviewRequested: "support_review_requested"
        case .helpfulFeedbackSent: "support_helpful_feedback_sent"
        }
    }

    /// Parameters for analytics, with snake_case keys.
    public var parameters: [String: String] {
        switch self {
        case .pushPermission(let granted): ["granted": granted ? "true" : "false"]
        case .pushOpened(let kind): ["kind": kind]
        case .whatsNewShown(let count): ["count": String(count)]
        case .helpfulCardShown, .reviewRequested: [:]
        case .helpfulCardAnswered(let answer): ["answer": answer.rawValue]
        case .helpfulFeedbackSent(let reason): ["reason": reason?.rawValue ?? "none"]
        }
    }
}

/// What the person did with the "Tell us what you think" card.
public enum SupportHelpfulAnswer: String, Sendable {
    /// Not sent since 0.3.1: the card no longer asks a question.
    @available(*, deprecated, message: "The card no longer asks a question; it is not sent since 0.3.1.")
    case yes
    /// Not sent since 0.3.1: replaced by `feedback`.
    @available(*, deprecated, message: "Replaced by .feedback; it is not sent since 0.3.1.")
    case no
    /// Dismissed ("Not now").
    case later
    /// Opened the feedback form.
    case feedback
}

/// Why it isn't helping, from the chips of "Tell us more".
public enum SupportFeedbackReason: String, CaseIterable, Sendable, Identifiable {
    case missingFeature = "missing_feature"
    case somethingBroken = "something_broken"
    case tooExpensive = "too_expensive"
    case hardToUse = "hard_to_use"
    case other

    public var id: String { rawValue }

    /// The kind of ticket it creates: an idea, a problem or a question.
    var ticketKind: TicketKind {
        switch self {
        case .missingFeature: .idea
        case .somethingBroken: .problem
        case .tooExpensive, .hardToUse, .other: .question
        }
    }
}

extension SupportKit {
    private static let eventHandler = OSAllocatedUnfairLock<(@Sendable (SupportEvent) -> Void)?>(initialState: nil)

    /// Called on the main thread for each `SupportEvent`, for the app's analytics.
    ///
    ///     SupportKit.onEvent = { Analytics.log($0.name, $0.parameters) }
    public static var onEvent: (@Sendable (SupportEvent) -> Void)? {
        get { eventHandler.withLock { $0 } }
        set { eventHandler.withLock { $0 = newValue } }
    }

    static func emit(_ event: SupportEvent) {
        guard let handler = onEvent else { return }
        Task { @MainActor in handler(event) }
    }
}
