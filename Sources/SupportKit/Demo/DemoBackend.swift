import Foundation
import UIKit

extension SupportKit {
    /// Demo data with no network, for Xcode previews, the Example app and UI tests.
    /// `failing: true` makes every call fail like an offline phone.
    @_spi(Demo)
    public static func configureDemo(appSlug: String = "demo", failing: Bool = false, anonymous: Bool = true) {
        install(State(
            appSlug: appSlug,
            environment: .production,
            backend: DemoBackend(failing: failing),
            isAnonymous: anonymous,
            purchaserID: nil,
            entitlements: nil,
            unreadProvider: nil
        ))
    }
}

/// An in-memory support service with a few conversations and ideas.
actor DemoBackend: SupportBackend {
    private let failing: Bool
    private var tickets: [Int: TicketDetail] = [:]
    private var unreadByTicket: [Int: Int] = [:]
    private var ideaList: [Idea]
    private var nextNumber = 1043
    private var nextID = 500
    private var launchesSeen = false

    init(failing: Bool = false, now: Date = Date()) {
        self.failing = failing
        let team = SupportPerson(id: 2, name: "Sofi", isAgent: true)
        let me = SupportPerson(id: 1, name: "", isAgent: false)
        ideaList = [
            Idea(id: 1, title: "Apple Health sync", description: "Write fasting windows to Apple Health.", status: .inProgress,
                 voteCount: 128, voted: false, mine: false, launchedAt: nil, launchedVersion: nil),
            Idea(id: 2, title: "Dark mode for the widget", description: "A dark lock screen widget.", status: .planned,
                 voteCount: 41, voted: true, mine: true, launchedAt: nil, launchedVersion: nil),
            Idea(id: 3, title: "Custom fasting plans", description: "Create a plan with my own hours.", status: .underReview,
                 voteCount: 23, voted: false, mine: false, launchedAt: nil, launchedVersion: nil),
            Idea(id: 4, title: "Reminders before the window ends", description: "A notification 30 minutes before.", status: .shipped,
                 voteCount: 87, voted: true, mine: false, launchedAt: now.addingTimeInterval(-86_400 * 5), launchedVersion: "5.3")
        ]
        tickets[1042] = TicketDetail(
            number: 1042, title: "The timer stopped overnight",
            description: "I started a 16:8 fast and in the morning the timer showed 0.",
            type: "bug", status: "open", stage: "waiting_response", createdAt: now.addingTimeInterval(-86_400 * 2), reporter: me,
            attachments: [],
            comments: [
                SupportComment(id: 10, author: team, content: "Thanks for writing! Was Low Power Mode on?", attachments: [],
                               createdAt: now.addingTimeInterval(-86_400)),
                SupportComment(id: 11, author: me, content: "Yes, it was.", attachments: [], createdAt: now.addingTimeInterval(-80_000)),
                SupportComment(id: 12, author: team, content: "That was it: 5.3 fixes it. Update and it keeps running.",
                               attachments: [], createdAt: now.addingTimeInterval(-3_600))
            ],
            csatEligible: false, hasCSAT: false, canReopen: false, roadmapItem: nil)
        unreadByTicket[1042] = 1
        tickets[1040] = TicketDetail(
            number: 1040, title: "Dark mode for the widget", description: "Could the widget follow dark mode?",
            type: "feature", status: "open", stage: "saved_as_suggestion", createdAt: now.addingTimeInterval(-86_400 * 9), reporter: me,
            attachments: [], comments: [], csatEligible: false, hasCSAT: false, canReopen: false,
            roadmapItem: LinkedIdea(id: 2, title: "Dark mode for the widget", status: .planned, voteCount: 41))
        tickets[1031] = TicketDetail(
            number: 1031, title: "How do I restore Premium?", description: "I changed phones.",
            type: "support", status: "closed", stage: "resolved", createdAt: now.addingTimeInterval(-86_400 * 30), reporter: me,
            attachments: [],
            comments: [SupportComment(id: 5, author: team, content: "Settings → Restore purchases. Done!", attachments: [],
                                      createdAt: now.addingTimeInterval(-86_400 * 29))],
            csatEligible: true, hasCSAT: true, canReopen: true, roadmapItem: nil)
    }

    private func check() throws {
        if failing { throw SupportError.transport(.notConnectedToInternet) }
    }

    private func summary(_ detail: TicketDetail) -> TicketSummary {
        let last = detail.comments.last
        return TicketSummary(
            number: detail.number, title: detail.title, type: detail.type, status: detail.status, stage: detail.stage,
            unread: unreadByTicket[detail.number] ?? 0,
            lastActivityAt: last?.createdAt ?? detail.createdAt,
            lastMessagePreview: last?.content ?? detail.description,
            lastMessageAuthorName: last?.author?.isAgent == true ? last?.author?.name : nil,
            lastMessageFromReporter: last.map { !($0.author?.isAgent ?? false) } ?? true,
            roadmapItem: detail.roadmapItem.map { ref in
                ideaList.first { $0.id == ref.id }.map { LinkedIdea(id: $0.id, title: $0.title, status: $0.status, voteCount: $0.voteCount) } ?? ref
            })
    }

    func me() async throws -> SupportMe {
        try check()
        return SupportMe(anonymous: true, contactEmail: nil, appName: nil)
    }

    func unread() async throws -> SupportUnread {
        try check()
        let replies = unreadByTicket.values.reduce(0, +)
        let launches = launchesSeen ? 0 : ideaList.filter { $0.status == .shipped && $0.voted }.count
        return SupportUnread(total: replies + launches, replies: replies, launches: launches)
    }

    func tickets(_ status: TicketListStatus) async throws -> [TicketSummary] {
        try check()
        return tickets.values
            .filter { status == .all || (status == .open) == $0.isOpen }
            .map(summary)
    }

    func ticket(_ number: Int) async throws -> TicketDetail {
        try check()
        guard let detail = tickets[number] else { throw SupportError.http(status: 404) }
        return detail
    }

    func createTicket(_ ticket: NewTicket) async throws -> TicketSummary {
        try check()
        nextNumber += 1
        let detail = TicketDetail(
            number: nextNumber, title: ticket.title, description: ticket.description, type: ticket.kind.apiType,
            status: "open", stage: "new", createdAt: Date(), reporter: SupportPerson(id: 1, name: "", isAgent: false),
            attachments: ticket.attachmentIDs.map { AttachmentInfo(id: $0, filename: "photo.jpg", mimetype: "image/jpeg", size: 1) },
            comments: [], csatEligible: false, hasCSAT: false, canReopen: false, roadmapItem: nil)
        tickets[nextNumber] = detail
        return summary(detail)
    }

    func comment(on number: Int, content: String, attachmentIDs: [Int]) async throws {
        try check()
        guard var detail = tickets[number] else { throw SupportError.http(status: 404) }
        nextID += 1
        detail.comments.append(SupportComment(
            id: nextID, author: SupportPerson(id: 1, name: "", isAgent: false), content: content,
            attachments: attachmentIDs.map { AttachmentInfo(id: $0, filename: "photo.jpg", mimetype: "image/jpeg", size: 1) },
            createdAt: Date()))
        detail.stage = "client_replied"
        tickets[number] = detail
    }

    func markRead(_ number: Int) async throws {
        try check()
        unreadByTicket[number] = 0
    }

    func csat(_ number: Int, score: Int) async throws {
        try check()
        tickets[number]?.hasCSAT = true
    }

    func close(_ number: Int) async throws {
        try check()
        tickets[number]?.status = "closed"
        tickets[number]?.stage = "resolved"
        tickets[number]?.canReopen = true
    }

    func reopen(_ number: Int) async throws {
        try check()
        tickets[number]?.status = "open"
        tickets[number]?.stage = "client_replied"
    }

    private var uploads: [Int: Data] = [:]

    func upload(_ file: UploadFile, ticket number: Int?) async throws -> Int {
        try check()
        nextID += 1
        uploads[nextID] = file.data
        return nextID
    }

    func attachmentData(ticket number: Int, id: Int) async throws -> Data {
        try check()
        if let data = uploads[id] { return data }
        throw SupportError.http(status: 404)
    }

    func ideas() async throws -> [Idea] {
        try check()
        return ideaList
    }

    func similarIdeas(_ query: String) async throws -> [Idea] {
        try check()
        return IdeaMatcher.similar(to: query, in: ideaList.filter { $0.status != .shipped })
    }

    func vote(_ id: Int, on: Bool) async throws -> VoteResult {
        try check()
        guard let index = ideaList.firstIndex(where: { $0.id == id }) else { throw SupportError.http(status: 404) }
        if ideaList[index].voted != on {
            ideaList[index].voted = on
            ideaList[index].voteCount += on ? 1 : -1
        }
        return VoteResult(voteCount: ideaList[index].voteCount, voted: on)
    }

    func markIdeasSeen() async throws {
        try check()
        launchesSeen = true
    }

    func registerDevice(_ device: PushDevice) async throws {
        try check()
    }

    func unregisterDevice(token: String) async throws {
        try check()
    }
}
