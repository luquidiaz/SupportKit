import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class ComposerViewModel {
    let kind: TicketKind
    let showsEmail: Bool
    var text = "" {
        didSet { if kind == .idea, text != oldValue { scheduleSimilar() } }
    }
    var email = ""
    private(set) var attachments: [PendingAttachment] = []
    private(set) var similar: [Idea] = []
    private(set) var isSending = false
    var failed = false

    static let maxAttachments = 5

    @ObservationIgnored private let backend: (any SupportBackend)?
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private(set) var searchTask: Task<Void, Never>?
    @ObservationIgnored private var voting: Set<Int> = []

    init(
        kind: TicketKind,
        backend: (any SupportBackend)? = SupportKit.backend,
        showsEmail: Bool = SupportKit.context.isAnonymous,
        screenshot: UIImage? = nil,
        debounce: Duration = .milliseconds(300)
    ) {
        self.kind = kind
        self.backend = backend
        self.showsEmail = showsEmail && kind != .idea
        self.debounce = debounce
        if let screenshot, kind != .idea, let data = ImageProcessing.jpeg(from: screenshot), let preview = UIImage(data: data) {
            attachments = [PendingAttachment(preview: preview, data: data)]
        }
    }

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    var emailIsValid: Bool {
        let value = trimmedEmail
        guard !value.isEmpty else { return true }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".")
            && !parts[1].hasSuffix(".") && !value.contains(" ")
    }

    var hasContent: Bool { !trimmedText.isEmpty || !attachments.isEmpty }
    var canSend: Bool { !trimmedText.isEmpty && emailIsValid && !isSending && backend != nil }
    var canAddAttachment: Bool { attachments.count < Self.maxAttachments }

    func loadContactEmail() async {
        guard showsEmail, email.isEmpty, let backend, let me = try? await backend.me() else { return }
        if email.isEmpty, let stored = me.contactEmail { email = stored }
    }

    // MARK: Similar ideas

    /// Debounced (300 ms by default): only the last text typed asks, and only from 3 characters.
    func scheduleSimilar() {
        searchTask?.cancel()
        let query = trimmedText
        guard query.count >= 3, let backend else {
            searchTask = nil
            similar = []
            return
        }
        let delay = debounce
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let found = try? await backend.similarIdeas(query)
            guard !Task.isCancelled, let self else { return }
            self.similar = found ?? []
        }
    }

    func vote(_ idea: Idea) async {
        guard let backend, !voting.contains(idea.id) else { return }
        voting.insert(idea.id)
        defer { voting.remove(idea.id) }
        _ = await Voting.toggle(idea, backend: backend) { self.similar.replace($0) }
    }

    // MARK: Attachments

    func add(_ attachment: PendingAttachment) {
        guard canAddAttachment else { return }
        attachments.append(attachment)
    }

    func remove(_ id: UUID) {
        attachments.removeAll { $0.id == id }
    }

    // MARK: Send

    /// Uploads the photos, then creates the ticket. Returns its number, or `nil` (and `failed`) when it couldn't.
    func send() async -> Int? {
        guard canSend, let backend else { return nil }
        isSending = true
        failed = false
        defer { isSending = false }
        do {
            var ids: [Int] = []
            for attachment in attachments {
                ids.append(try await backend.upload(attachment.file, ticket: nil))
            }
            let description = trimmedText
            let ticket = try await backend.createTicket(NewTicket(
                kind: kind,
                title: NewTicket.title(from: description),
                description: description,
                attachmentIDs: ids,
                contactEmail: showsEmail && !trimmedEmail.isEmpty ? trimmedEmail : nil
            ))
            SupportKit.engaged()
            return ticket.number
        } catch {
            failed = true
            return nil
        }
    }
}
