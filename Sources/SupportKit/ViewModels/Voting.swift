import Foundation

/// Optimistic votes: the count moves at once and goes back if the server says no.
enum Voting {
    static func toggled(_ idea: Idea) -> Idea {
        var next = idea
        next.voted.toggle()
        next.voteCount = max(0, idea.voteCount + (next.voted ? 1 : -1))
        return next
    }

    /// Applies the vote through `update` (optimistic, then the server's numbers, or back to `idea`).
    /// Returns `false` when it rolled back.
    @MainActor
    static func toggle(_ idea: Idea, backend: any SupportBackend, update: (Idea) -> Void) async -> Bool {
        let optimistic = toggled(idea)
        update(optimistic)
        do {
            let result = try await backend.vote(idea.id, on: optimistic.voted)
            var confirmed = optimistic
            confirmed.voteCount = result.voteCount
            confirmed.voted = result.voted
            update(confirmed)
            if confirmed.voted { SupportKit.engaged() }
            return true
        } catch {
            update(idea)
            return false
        }
    }
}

extension Array where Element == Idea {
    mutating func replace(_ idea: Idea) {
        if let index = firstIndex(where: { $0.id == idea.id }) { self[index] = idea }
    }
}

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed
}
