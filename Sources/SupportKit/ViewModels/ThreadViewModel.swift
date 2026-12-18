import Foundation
import Observation

/// One bubble of the conversation.
struct ThreadMessage: Identifiable, Equatable {
    var id: String
    var authorName: String
    var isMine: Bool
    var text: String
    var attachments: [AttachmentInfo]
    var date: Date?
}

@MainActor
@Observable
final class ThreadViewModel {
    let number: Int
    let context: SupportContext
    private(set) var state: LoadState = .idle
    private(set) var detail: TicketDetail?
    private(set) var isSending = false
    private(set) var csatState: CSATState = .unanswered
    private(set) var pending: [PendingAttachment] = []
    var draft = ""
    var failed = false
    /// Bumped by "Not yet" so the view focuses the message field.
    private(set) var focusRequest = 0

    enum CSATState: Equatable {
        case unanswered
        case dismissed
        case answering
        case thanked
    }

    @ObservationIgnored private let backend: (any SupportBackend)?

    init(number: Int, backend: (any SupportBackend)? = SupportKit.backend, context: SupportContext = SupportKit.context) {
        self.number = number
        self.backend = backend
        self.context = context
    }

    var title: String { detail?.title ?? "" }

    var messages: [ThreadMessage] {
        guard let detail else { return [] }
        let commentAttachmentIDs = Set(detail.comments.flatMap { $0.attachments.map(\.id) })
        var list = [ThreadMessage(
            id: "ticket",
            authorName: L10n.you,
            isMine: true,
            text: detail.description,
            attachments: detail.attachments.filter { !commentAttachmentIDs.contains($0.id) },
            date: detail.createdAt
        )]
        for comment in detail.comments {
            let fromTeam = comment.author?.isAgent ?? false
            let name = comment.author?.name.trimmingCharacters(in: .whitespaces) ?? ""
            list.append(ThreadMessage(
                id: "c\(comment.id)",
                authorName: fromTeam ? (name.isEmpty ? context.appName : name) : L10n.you,
                isMine: !fromTeam,
                text: comment.content,
                attachments: comment.attachments,
                date: comment.createdAt
            ))
        }
        return list
    }

    /// "Did this solve it?": the team spoke last and marked it resolved or is waiting for an answer.
    var showsCSAT: Bool {
        guard let detail, csatState == .unanswered || csatState == .answering, !detail.hasCSAT else { return false }
        guard let last = detail.comments.last, last.author?.isAgent == true else { return false }
        return detail.stage == "resolved" || detail.stage == "waiting_response"
    }

    var canWrite: Bool { detail.map { $0.isOpen || $0.canReopen } ?? false }

    var canSend: Bool {
        (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty) && !isSending && canWrite
    }

    func load() async {
        guard let backend else {
            state = .failed
            return
        }
        if detail == nil { state = .loading }
        do {
            detail = try await backend.ticket(number)
            state = .loaded
            try? await backend.markRead(number)
            await SupportCenter.shared.refresh(force: true)
        } catch {
            if detail == nil { state = .failed }
        }
    }

    func add(_ attachment: PendingAttachment) {
        guard pending.count < ComposerViewModel.maxAttachments else { return }
        pending.append(attachment)
    }

    func remove(_ id: UUID) {
        pending.removeAll { $0.id == id }
    }

    /// Writing in a closed conversation that can still reopen reopens it first.
    func send() async {
        guard canSend, let backend, let detail else { return }
        isSending = true
        failed = false
        defer { isSending = false }
        do {
            if !detail.isOpen { try await backend.reopen(number) }
            var ids: [Int] = []
            for attachment in pending {
                ids.append(try await backend.upload(attachment.file, ticket: number))
            }
            try await backend.comment(on: number, content: draft.trimmingCharacters(in: .whitespacesAndNewlines), attachmentIDs: ids)
            draft = ""
            pending = []
            SupportKit.engaged()
            if csatState == .unanswered { csatState = .dismissed }
            self.detail = try await backend.ticket(number)
        } catch {
            failed = true
        }
    }

    /// Yes: close (it becomes resolved) and rate it 3, the top of the API's 1–3 scale. Not yet: write.
    func answerCSAT(solved: Bool) async {
        guard solved else {
            csatState = .dismissed
            focusRequest += 1
            return
        }
        guard let backend, let detail else { return }
        csatState = .answering
        do {
            if detail.isOpen { try await backend.close(number) }
            try? await backend.csat(number, score: 3)
            csatState = .thanked
            self.detail = try? await backend.ticket(number)
        } catch {
            csatState = .unanswered
            failed = true
        }
    }
}
