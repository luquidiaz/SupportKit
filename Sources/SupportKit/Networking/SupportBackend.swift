import Foundation

/// Everything the screens need from the support service. `SupportAPI` talks to the real one;
/// tests and the demo use their own.
protocol SupportBackend: Sendable {
    func me() async throws -> SupportMe
    func unread() async throws -> SupportUnread
    func tickets(_ status: TicketListStatus) async throws -> [TicketSummary]
    func ticket(_ number: Int) async throws -> TicketDetail
    func createTicket(_ ticket: NewTicket) async throws -> TicketSummary
    func comment(on number: Int, content: String, attachmentIDs: [Int]) async throws
    func markRead(_ number: Int) async throws
    func csat(_ number: Int, score: Int) async throws
    func close(_ number: Int) async throws
    func reopen(_ number: Int) async throws
    func upload(_ file: UploadFile, ticket number: Int?) async throws -> Int
    func attachmentData(ticket number: Int, id: Int) async throws -> Data
    func ideas() async throws -> [Idea]
    func similarIdeas(_ query: String) async throws -> [Idea]
    func vote(_ id: Int, on: Bool) async throws -> VoteResult
    func markIdeasSeen() async throws
    func registerDevice(_ device: PushDevice) async throws
    func unregisterDevice(token: String) async throws
}

/// Local ranking for servers without `GET /roadmap/similar`: shared words with the title count double.
enum IdeaMatcher {
    static func words(_ text: String) -> Set<String> {
        Set(
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 3 }
        )
    }

    static func similar(to query: String, in ideas: [Idea], limit: Int = 5) -> [Idea] {
        let wanted = words(query)
        guard !wanted.isEmpty else { return [] }
        let scored = ideas.compactMap { idea -> (Idea, Int)? in
            let title = words(idea.title)
            let body = words(idea.description)
            let score = wanted.reduce(0) { total, word in
                let inTitle = title.contains { $0.hasPrefix(word) || word.hasPrefix($0) }
                let inBody = body.contains { $0.hasPrefix(word) }
                return total + (inTitle ? 2 : 0) + (inBody ? 1 : 0)
            }
            return score > 0 ? (idea, score) : nil
        }
        return scored
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.voteCount > $1.0.voteCount }
            .prefix(limit)
            .map(\.0)
    }
}
