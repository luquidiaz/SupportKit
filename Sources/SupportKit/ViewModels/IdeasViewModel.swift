import Foundation
import Observation

@MainActor
@Observable
final class IdeasViewModel {
    private(set) var state: LoadState = .idle
    private(set) var ideas: [Idea] = []
    private(set) var isUnavailable = false
    var query = ""

    @ObservationIgnored private let backend: (any SupportBackend)?
    @ObservationIgnored private var markedSeen = false
    @ObservationIgnored private var voting: Set<Int> = []

    static let order: [IdeaStatus] = [.inProgress, .planned, .underReview, .shipped]

    init(backend: (any SupportBackend)? = SupportKit.backend) {
        self.backend = backend
    }

    struct Section: Identifiable, Equatable {
        var status: IdeaStatus
        var ideas: [Idea]
        var id: String { status.rawValue }
    }

    var sections: [Section] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = needle.isEmpty ? ideas : ideas.filter {
            $0.title.localizedStandardContains(needle) || $0.description.localizedStandardContains(needle)
        }
        return Self.order.compactMap { status in
            var group = visible.filter { $0.status == status }
            guard !group.isEmpty else { return nil }
            if status == .shipped {
                group.sort { ($0.launchedAt ?? .distantPast) > ($1.launchedAt ?? .distantPast) }
            } else {
                group.sort { $0.voteCount != $1.voteCount ? $0.voteCount > $1.voteCount : $0.id > $1.id }
            }
            return Section(status: status, ideas: group)
        }
    }

    func load() async {
        guard let backend else {
            state = .failed
            return
        }
        if ideas.isEmpty { state = .loading }
        do {
            ideas = try await backend.ideas()
            state = .loaded
            isUnavailable = false
            if !markedSeen {
                markedSeen = true
                try? await backend.markIdeasSeen()
                SupportCenter.shared.ideasSeen()
            }
        } catch {
            isUnavailable = error.supportUnavailable
            if ideas.isEmpty { state = .failed }
        }
    }

    func vote(_ idea: Idea) async {
        guard let backend, !voting.contains(idea.id) else { return }
        voting.insert(idea.id)
        defer { voting.remove(idea.id) }
        _ = await Voting.toggle(idea, backend: backend) { self.ideas.replace($0) }
    }
}
