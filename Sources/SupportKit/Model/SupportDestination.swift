import Foundation

/// A screen of the support flow, for `SupportKit.present(_:)` and `.supportSheet(item:)`.
public enum SupportDestination: Hashable, Sendable, Identifiable {
    /// "Help & Feedback": actions, conversations and ideas.
    case hub
    /// The composer for "Report a problem".
    case problem
    /// The composer for "Suggest a feature" (with similar ideas while typing).
    case idea
    /// The composer for "Ask a question".
    case question
    /// The ideas list (votes and what shipped).
    case ideas
    /// One conversation, by ticket number.
    case thread(Int)

    public var id: String {
        switch self {
        case .hub: "hub"
        case .problem: "problem"
        case .idea: "idea"
        case .question: "question"
        case .ideas: "ideas"
        case .thread(let number): "thread-\(number)"
        }
    }

    var composerKind: TicketKind? {
        switch self {
        case .problem: .problem
        case .idea: .idea
        case .question: .question
        default: nil
        }
    }
}
