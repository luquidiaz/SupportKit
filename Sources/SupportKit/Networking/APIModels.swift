import Foundation

// Wire shapes. Every field the package can live without is optional, and the names of the
// current server and of the native contract are both read, so the server can move without
// breaking a shipped app. Keys arrive in snake_case (`convertFromSnakeCase`).

struct ItemsDTO<T: Decodable>: Decodable {
    var items: [T]?
}

struct SessionDTO: Decodable {
    var sessionToken: String?
    var expiresAt: FlexibleDate?
    var url: String?
}

/// RFC 3339 text or a unix timestamp (seconds, or milliseconds when it is that big). Unreadable reads as `nil`.
struct FlexibleDate: Decodable, Equatable {
    var date: Date?

    init(date: Date?) { self.date = date }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            date = SupportDates.parse(text)
        } else if let number = try? container.decode(Double.self) {
            date = Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
        } else {
            date = nil
        }
    }
}

struct PersonDTO: Decodable {
    var id: Int?
    var name: String?
    var isAgent: Bool?

    var model: SupportPerson { SupportPerson(id: id ?? 0, name: name ?? "", isAgent: isAgent ?? false) }
}

struct AttachmentDTO: Decodable {
    var id: Int
    var filename: String?
    var mimetype: String?
    var size: Int?

    var model: AttachmentInfo {
        AttachmentInfo(id: id, filename: filename ?? "", mimetype: mimetype ?? "application/octet-stream", size: size ?? 0)
    }
}

struct LastMessageDTO: Decodable {
    var authorName: String?
    var excerpt: String?
    var isFromReporter: Bool?
    var createdAt: FlexibleDate?
}

struct RoadmapRefDTO: Decodable {
    var id: Int
    var title: String?
    var status: String?
    var voteCount: Int?

    var model: LinkedIdea {
        LinkedIdea(id: id, title: title ?? "", status: IdeaStatus(api: status), voteCount: voteCount ?? 0)
    }
}

struct CommentDTO: Decodable {
    var id: Int
    var author: PersonDTO?
    var content: String?
    var body: String?
    var kind: String?
    var isInternal: Bool?
    var attachments: [AttachmentDTO]?
    var createdAt: FlexibleDate?
}

struct CSATDTO: Decodable {
    var score: Int?
}

struct TicketDTO: Decodable {
    var number: Int
    var title: String?
    var description: String?
    var type: String?
    var status: String?
    var stage: String?
    /// A count, or `true`/`false` (native contract): `unread_count` wins when both come.
    var unread: FlexibleCount?
    var unreadCount: Int?
    var lastActivityAt: FlexibleDate?
    var updatedAt: FlexibleDate?
    var createdAt: FlexibleDate?
    var lastMessagePreview: String?
    var lastMessageAuthorName: String?
    var lastMessage: LastMessageDTO?
    var roadmapItem: RoadmapRefDTO?
    var reporter: PersonDTO?
    var attachments: [AttachmentDTO]?
    var comments: [CommentDTO]?
    var csatEligible: Bool?
    var csat: CSATDTO?
    var canReopen: Bool?

    var summary: TicketSummary {
        TicketSummary(
            number: number,
            title: title ?? "",
            type: type ?? "",
            status: status ?? "open",
            stage: stage ?? "",
            unread: unreadCount ?? unread?.value ?? 0,
            lastActivityAt: lastActivityAt?.date ?? lastMessage?.createdAt?.date ?? updatedAt?.date ?? createdAt?.date,
            lastMessagePreview: lastMessagePreview ?? lastMessage?.excerpt,
            lastMessageAuthorName: lastMessageAuthorName ?? lastMessage?.authorName,
            lastMessageFromReporter: lastMessage?.isFromReporter,
            roadmapItem: roadmapItem?.model
        )
    }

    var detail: TicketDetail {
        let visible = (comments ?? []).filter { ($0.kind ?? "message") == "message" && $0.isInternal != true }
        return TicketDetail(
            number: number,
            title: title ?? "",
            description: description ?? "",
            type: type ?? "",
            status: status ?? "open",
            stage: stage ?? "",
            createdAt: createdAt?.date,
            reporter: reporter?.model,
            attachments: (attachments ?? []).map(\.model),
            comments: visible.map {
                SupportComment(
                    id: $0.id,
                    author: $0.author?.model,
                    content: $0.content ?? $0.body ?? "",
                    attachments: ($0.attachments ?? []).map(\.model),
                    createdAt: $0.createdAt?.date
                )
            },
            csatEligible: csatEligible ?? false,
            hasCSAT: csat?.score != nil,
            canReopen: canReopen ?? false,
            roadmapItem: roadmapItem?.model
        )
    }
}

struct IdeaDTO: Decodable {
    var id: Int?
    var title: String?
    var description: String?
    var status: String?
    var voteCount: Int?
    var voted: Bool?
    var hasVoted: Bool?
    var mine: Bool?
    var launchedAt: FlexibleDate?
    var launchedVersion: String?
    var releaseUrl: String?

    var model: Idea? {
        guard let id else { return nil }
        return Idea(
            id: id,
            title: title ?? "",
            description: description ?? "",
            status: IdeaStatus(api: status),
            voteCount: voteCount ?? 0,
            voted: voted ?? hasVoted ?? false,
            mine: mine ?? false,
            launchedAt: launchedAt?.date,
            launchedVersion: launchedVersion,
            releaseURL: releaseUrl.flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        )
    }

    var vote: VoteResult? {
        guard let count = voteCount, let voted = voted ?? hasVoted else { return nil }
        return VoteResult(voteCount: count, voted: voted)
    }
}

/// An `Int`, a `Bool` (1 or 0), or an array whose length is the count.
struct FlexibleCount: Decodable {
    var value: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            value = number
        } else if let flag = try? container.decode(Bool.self) {
            value = flag ? 1 : 0
        } else if let list = try? container.decode([AnyDecodable].self) {
            value = list.count
        } else {
            value = 0
        }
    }

    struct AnyDecodable: Decodable {
        init(from decoder: Decoder) throws {}
    }
}

struct UnreadDTO: Decodable {
    var unread: Int?
    var tickets: FlexibleCount?
    var launches: FlexibleCount?
}

struct MeDTO: Decodable {
    var anonymous: Bool?
    var contactEmail: String?
    var app: [String: String]?
}

struct UploadDTO: Decodable {
    var id: Int
    var uploadUrl: String
    var uploadHeaders: [String: String]?
}

struct URLDTO: Decodable {
    var url: String
}

// Request bodies.

struct CreateTicketBody: Encodable {
    var title: String
    var description: String
    var type: String
    var attachmentIDs: [Int]?
    var contactEmail: String?
    /// Free-form context the console shows next to the ticket (`source`, `reason`).
    var context: [String: String]?

    enum CodingKeys: String, CodingKey {
        case title, description, type, context
        case attachmentIDs = "attachment_ids"
        case contactEmail = "contact_email"
    }
}

/// `POST /me/devices`. `topic` is the bundle id; the server only accepts the app's own.
struct DeviceBody: Encodable {
    var token: String
    var topic: String
    var environment: String
    var platform: String
    var locale: String?
    var appVersion: String?

    init(_ device: PushDevice) {
        token = device.token
        topic = device.topic
        environment = device.environment.rawValue
        platform = "ios"
        locale = device.locale
        appVersion = device.appVersion
    }

    enum CodingKeys: String, CodingKey {
        case token, topic, environment, platform, locale
        case appVersion = "app_version"
    }
}

/// The server reads `content` (it is `body` in the native draft of the contract).
struct CommentBody: Encodable {
    var content: String
    var attachmentIDs: [Int]?

    enum CodingKeys: String, CodingKey {
        case content
        case attachmentIDs = "attachment_ids"
    }
}

struct AttachmentBody: Encodable {
    var filename: String
    var mimetype: String
    var size: Int
    var ticketNumber: Int?

    enum CodingKeys: String, CodingKey {
        case filename, mimetype, size
        case ticketNumber = "ticket_number"
    }
}

struct CSATBody: Encodable {
    var score: Int
    var comment: String?
}

struct ReasonBody: Encodable {
    var reason: String?
}

struct ExchangeBody: Encodable {
    var token: String
}

struct EmptyBody: Encodable {}
