import Foundation

/// What the person is writing about. Maps to the ticket `type` of the API.
enum TicketKind: String, Sendable, CaseIterable, Identifiable {
    case problem
    case idea
    case question

    var id: String { rawValue }

    var apiType: String {
        switch self {
        case .problem: "bug"
        case .idea: "feature"
        case .question: "support"
        }
    }
}

enum TicketListStatus: String, Sendable {
    case open
    case closed
    case all
}

struct SupportPerson: Equatable, Sendable {
    var id: Int
    var name: String
    var isAgent: Bool
}

struct AttachmentInfo: Equatable, Sendable, Identifiable {
    var id: Int
    var filename: String
    var mimetype: String
    var size: Int

    var isImage: Bool { mimetype.lowercased().hasPrefix("image/") }
}

struct LinkedIdea: Equatable, Sendable {
    var id: Int
    var title: String
    var status: IdeaStatus
    var voteCount: Int
}

/// A row of "Your conversations".
struct TicketSummary: Equatable, Sendable, Identifiable {
    var number: Int
    var title: String
    var type: String
    var status: String
    var stage: String
    var unread: Int
    var lastActivityAt: Date?
    var lastMessagePreview: String?
    var lastMessageAuthorName: String?
    /// `nil` when the server doesn't say.
    var lastMessageFromReporter: Bool?
    var roadmapItem: LinkedIdea?

    var id: Int { number }
    var isOpen: Bool { status == "open" }
}

struct SupportComment: Equatable, Sendable, Identifiable {
    var id: Int
    var author: SupportPerson?
    var content: String
    var attachments: [AttachmentInfo]
    var createdAt: Date?
}

struct TicketDetail: Equatable, Sendable {
    var number: Int
    var title: String
    var description: String
    var type: String
    var status: String
    var stage: String
    var createdAt: Date?
    var reporter: SupportPerson?
    var attachments: [AttachmentInfo]
    var comments: [SupportComment]
    var csatEligible: Bool
    var hasCSAT: Bool
    var canReopen: Bool
    var roadmapItem: LinkedIdea?

    var isOpen: Bool { status == "open" }
}

enum IdeaStatus: String, Sendable, CaseIterable {
    case inProgress = "in_progress"
    case planned
    case underReview = "upcoming"
    case shipped = "launched"

    /// Anything the package doesn't know yet reads as "Under review".
    init(api raw: String?) {
        self = raw.flatMap(IdeaStatus.init(rawValue:)) ?? .underReview
    }
}

struct Idea: Equatable, Sendable, Identifiable {
    var id: Int
    var title: String
    var description: String
    var status: IdeaStatus
    var voteCount: Int
    var voted: Bool
    var mine: Bool
    var launchedAt: Date?
    var launchedVersion: String?
    /// Release notes for the launch (`https` only).
    var releaseURL: URL?

    init(id: Int, title: String, description: String, status: IdeaStatus, voteCount: Int, voted: Bool, mine: Bool,
         launchedAt: Date?, launchedVersion: String?, releaseURL: URL? = nil) {
        self.id = id
        self.title = title
        self.description = description
        self.status = status
        self.voteCount = voteCount
        self.voted = voted
        self.mine = mine
        self.launchedAt = launchedAt
        self.launchedVersion = launchedVersion
        self.releaseURL = releaseURL
    }
}

struct VoteResult: Equatable, Sendable {
    var voteCount: Int
    var voted: Bool
}

/// `GET /me/unread`. `total` is what a badge shows: replies from the team not read yet plus ideas
/// you voted for that shipped since you last looked.
public struct SupportUnread: Equatable, Sendable {
    public var total: Int
    public var replies: Int
    public var launches: Int

    public init(total: Int, replies: Int, launches: Int) {
        self.total = max(0, total)
        self.replies = max(0, replies)
        self.launches = max(0, launches)
    }

    public static let zero = SupportUnread(total: 0, replies: 0, launches: 0)
}

struct SupportMe: Equatable, Sendable {
    var anonymous: Bool
    var contactEmail: String?
    var appName: String?
}

struct NewTicket: Equatable, Sendable {
    var kind: TicketKind
    var title: String
    var description: String
    var attachmentIDs: [Int]
    var contactEmail: String?
    var context: [String: String]? = nil

    /// The API asks for a title: the first line of the message, shortened.
    static func title(from description: String, limit: Int = 80) -> String {
        let firstLine = description
            .split(whereSeparator: \.isNewline)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard firstLine.count > limit else { return firstLine }
        let cut = firstLine.prefix(limit)
        let base = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return base.trimmingCharacters(in: .whitespaces) + "…"
    }
}

struct UploadFile: Equatable, Sendable {
    var data: Data
    var filename: String
    var mimetype: String
}
