import Foundation
import Observation

/// Shared state behind the badges and the reply banner. One refresh at a time; badges that appear
/// together share it.
@MainActor
@Observable
final class SupportCenter {
    static let shared = SupportCenter()

    private(set) var unread = SupportUnread.zero
    /// Support screens on screen right now: the banner and the shake gesture stay out of their way.
    private(set) var activeFlows = 0

    @ObservationIgnored private var inflight: Task<SupportUnread, Never>?
    @ObservationIgnored private var refreshedAt = Date.distantPast
    @ObservationIgnored private let backendProvider: @MainActor () -> (any SupportBackend)?
    @ObservationIgnored private let unreadProvider: @MainActor () -> (@Sendable () async throws -> Int)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date

    init(
        backend: @escaping @MainActor () -> (any SupportBackend)? = { SupportKit.backend },
        unreadProvider: @escaping @MainActor () -> (@Sendable () async throws -> Int)? = { SupportKit.unreadProvider },
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() }
    ) {
        self.backendProvider = backend
        self.unreadProvider = unreadProvider
        self.defaults = defaults
        self.now = now
    }

    var isShowingSupport: Bool { activeFlows > 0 }

    func flowAppeared() { activeFlows += 1 }
    func flowDisappeared() { activeFlows = max(0, activeFlows - 1) }

    func reset() {
        inflight?.cancel()
        inflight = nil
        unread = .zero
        refreshedAt = .distantPast
    }

    /// Asks again unless it asked in the last few seconds. Errors keep the last known value.
    @discardableResult
    func refresh(force: Bool = false) async -> SupportUnread {
        if let inflight { return await inflight.value }
        if !force, now().timeIntervalSince(refreshedAt) < 5 { return unread }
        guard let backend = backendProvider() else {
            unread = .zero
            return .zero
        }
        let provider = unreadProvider()
        let last = unread
        let task = Task<SupportUnread, Never> {
            if let provider {
                guard let count = try? await provider() else { return last }
                return SupportUnread(total: count, replies: count, launches: 0)
            }
            return (try? await backend.unread()) ?? last
        }
        inflight = task
        let value = await task.value
        inflight = nil
        refreshedAt = now()
        unread = value
        return value
    }

    /// The thread was opened: its replies are read. Saves a round trip before the badge drops.
    func markRead(_ ticket: TicketSummary) {
        guard ticket.unread > 0 else { return }
        let read = min(unread.replies, ticket.unread)
        unread = SupportUnread(total: unread.total - read, replies: unread.replies - read, launches: unread.launches)
    }

    func ideasSeen() {
        unread = SupportUnread(total: unread.total - unread.launches, replies: unread.replies, launches: 0)
    }

    // MARK: Reply banner

    struct Reply: Equatable, Identifiable {
        var number: Int
        var author: String?
        var preview: String
        var key: String
        var id: String { key }
    }

    private static let shownKey = "SupportKit.shownReplies"

    /// The newest reply from the team that hasn't been announced yet, or `nil`. Announced replies
    /// are remembered (the last 50), so each one shows once.
    func newReply() async -> Reply? {
        let summary = await refresh(force: true)
        guard summary.replies > 0, let backend = backendProvider() else { return nil }
        guard let open = try? await backend.tickets(.open) else { return nil }
        var candidates = open.filter { $0.unread > 0 && $0.lastMessageFromReporter != true }
        if candidates.isEmpty, let closed = try? await backend.tickets(.closed) {
            candidates = closed.filter { $0.unread > 0 && $0.lastMessageFromReporter != true }
        }
        guard let ticket = candidates.max(by: { ($0.lastActivityAt ?? .distantPast) < ($1.lastActivityAt ?? .distantPast) }) else {
            return nil
        }
        let stamp = Int(ticket.lastActivityAt?.timeIntervalSince1970 ?? 0)
        let key = "\(ticket.number)@\(stamp)#\(ticket.unread)"
        var shown = defaults.stringArray(forKey: Self.shownKey) ?? []
        guard !shown.contains(key) else { return nil }
        shown.append(key)
        defaults.set(Array(shown.suffix(50)), forKey: Self.shownKey)
        let preview = ticket.lastMessagePreview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ticket.title
        return Reply(number: ticket.number, author: ticket.lastMessageAuthorName, preview: preview, key: key)
    }
}
