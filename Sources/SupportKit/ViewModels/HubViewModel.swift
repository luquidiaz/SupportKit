import Foundation
import Observation

@MainActor
@Observable
final class HubViewModel {
    private(set) var state: LoadState = .idle
    private(set) var open: [TicketSummary] = []
    private(set) var resolved: [TicketSummary] = []
    private(set) var ideas: [Idea] = []
    /// `false` when the session can't read ideas (older server, missing scope): the idea sections hide.
    private(set) var ideasAvailable = true
    var showsResolved = false

    let context: SupportContext
    private let backend: (any SupportBackend)?
    private var voting: Set<Int> = []
    private var reportedSeen = false

    init(backend: (any SupportBackend)? = SupportKit.backend, context: SupportContext = SupportKit.context) {
        self.backend = backend
        self.context = context
    }

    var hasConversations: Bool { !open.isEmpty || !resolved.isEmpty }

    var popularIdeas: [Idea] {
        Array(ideas.filter { $0.status != .shipped }.sorted { $0.voteCount > $1.voteCount }.prefix(3))
    }

    var shippedIdeas: [Idea] {
        Array(ideas.filter { $0.status == .shipped }
            .sorted { ($0.launchedAt ?? .distantPast) > ($1.launchedAt ?? .distantPast) }
            .prefix(3))
    }

    func loadIfNeeded() async {
        guard state == .idle else { return }
        await load()
    }

    func load() async {
        guard let backend else {
            state = .failed
            return
        }
        if state != .loaded { state = .loading }
        async let openTickets = backend.tickets(.open)
        async let closedTickets = backend.tickets(.closed)
        async let ideaList = loadIdeas(backend)
        do {
            let (openList, closedList) = try await (openTickets, closedTickets)
            open = openList.sorted(by: Self.newestFirst)
            resolved = closedList.sorted(by: Self.newestFirst)
            state = .loaded
        } catch {
            if state != .loaded { state = .failed }
        }
        if let list = await ideaList { ideas = list }
        if hasConversations || ideas.contains(where: \.voted) { SupportKit.engaged(prompt: false) }
        await reportSeenIfShowingLaunches(backend)
    }

    /// The "New in…" section counts as seeing the launches: the badge stops counting them.
    private func reportSeenIfShowingLaunches(_ backend: any SupportBackend) async {
        guard !reportedSeen, !shippedIdeas.isEmpty else { return }
        reportedSeen = true
        try? await backend.markIdeasSeen()
        SupportCenter.shared.ideasSeen()
    }

    private func loadIdeas(_ backend: any SupportBackend) async -> [Idea]? {
        do {
            let list = try await backend.ideas()
            ideasAvailable = true
            return list
        } catch {
            if error.supportUnavailable { ideasAvailable = false }
            return nil
        }
    }

    func vote(_ idea: Idea) async {
        guard let backend, !voting.contains(idea.id) else { return }
        voting.insert(idea.id)
        defer { voting.remove(idea.id) }
        _ = await Voting.toggle(idea, backend: backend) { self.ideas.replace($0) }
    }

    /// The thread was opened: drop its unread mark here and in the badge.
    func didOpen(_ ticket: TicketSummary) {
        SupportCenter.shared.markRead(ticket)
        for index in open.indices where open[index].number == ticket.number { open[index].unread = 0 }
        for index in resolved.indices where resolved[index].number == ticket.number { resolved[index].unread = 0 }
    }

    static func newestFirst(_ a: TicketSummary, _ b: TicketSummary) -> Bool {
        (a.lastActivityAt ?? .distantPast) > (b.lastActivityAt ?? .distantPast)
    }
}
