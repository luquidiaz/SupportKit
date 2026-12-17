import Foundation
import Observation

/// State of one open support screen: ask for the link, show the page, fail with a retry.
/// A new instance (and a new link) every time support opens.
@MainActor
@Observable
final class SupportViewModel {
    enum Phase: Equatable {
        case loading
        case ready
        case failed
    }

    private(set) var phase: Phase = .loading
    /// The link the web view loads. `nil` while it is being requested or after a failure.
    private(set) var url: URL?

    private let fetchURL: @Sendable () async throws -> URL

    init(fetchURL: @escaping @Sendable () async throws -> URL = { try await SupportKit.sessionURL() }) {
        self.fetchURL = fetchURL
    }

    func start() async {
        guard url == nil else { return }
        phase = .loading
        do {
            let link = try await fetchURL()
            guard !Task.isCancelled else { return }
            url = link
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }

    /// The link is single use, so retrying always asks for a new one.
    func retry() async {
        url = nil
        phase = .loading
        await start()
    }

    func pageDidFinish() {
        if phase == .loading { phase = .ready }
    }

    func pageDidFail() {
        url = nil
        phase = .failed
    }
}
