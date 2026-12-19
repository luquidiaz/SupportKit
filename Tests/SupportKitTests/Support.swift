import Foundation
import UIKit
@testable import SupportKit

/// Answers every request of a session built with `makeSession()`. One shared handler,
/// so every suite that uses it is `.serialized` and lives in `NetworkTests.swift`.
final class MockURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    nonisolated(unsafe) static var handler: Handler?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func reset() {
        handler = nil
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var captured = request
        if captured.httpBody == nil, let stream = captured.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            captured.httpBody = data
        }
        Self.requests.append(captured)
        do {
            guard let handler = Self.handler else { throw URLError(.badServerResponse) }
            let (response, data) = try handler(captured)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func reply(_ status: Int, _ json: String, for request: URLRequest) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }
}

final class InMemoryDeviceIDStore: DeviceIDStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private(set) var saveCount = 0

    init(_ value: String? = nil) { self.value = value }

    func load() -> String? { lock.withLock { value } }

    func save(_ id: String) -> Bool {
        lock.withLock {
            value = id
            saveCount += 1
            return true
        }
    }
}

extension SupportDeviceInfo {
    static let fixture = SupportDeviceInfo(
        locale: "es-AR", appVersion: "2.3.1", build: "45", osVersion: "26.1", deviceModel: "iPhone17,1"
    )
}

extension MockURLProtocol {
    /// Routes by "METHOD /path".
    static func route(_ routes: [String: @Sendable (URLRequest) throws -> (Int, String)]) {
        handler = { request in
            let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
            guard let route = routes[key] else { return reply(404, #"{"code":"not_found"}"#, for: request) }
            let (status, body) = try route(request)
            return reply(status, body, for: request)
        }
    }

    static func requests(_ method: String, _ path: String) -> [URLRequest] {
        requests.filter { $0.httpMethod == method && $0.url?.path == path }
    }
}

/// A support service in memory with knobs for each test.
actor FakeBackend: SupportBackend {
    var openTickets: [TicketSummary] = []
    var closedTickets: [TicketSummary] = []
    var detail: TicketDetail?
    var ideaList: [Idea] = []
    var similarResult: [Idea] = []
    var unreadValue = SupportUnread.zero
    var failVotes = false
    var ideasError: SupportError?
    var failEverything = false

    private(set) var similarQueries: [String] = []
    private(set) var created: [NewTicket] = []
    private(set) var uploads: [(UploadFile, Int?)] = []
    private(set) var calls: [String] = []
    private(set) var unreadCalls = 0
    private(set) var seenCalls = 0

    func set(open: [TicketSummary] = [], closed: [TicketSummary] = []) { openTickets = open; closedTickets = closed }
    func set(detail: TicketDetail?) { self.detail = detail }
    func set(ideas: [Idea]) { ideaList = ideas }
    func set(similar: [Idea]) { similarResult = similar }
    func set(unread: SupportUnread) { unreadValue = unread }
    func set(failVotes: Bool) { self.failVotes = failVotes }
    func set(ideasError: SupportError?) { self.ideasError = ideasError }
    func set(failEverything: Bool) { self.failEverything = failEverything }

    private func check(_ name: String) throws {
        calls.append(name)
        if failEverything { throw SupportError.transport(.notConnectedToInternet) }
    }

    func me() async throws -> SupportMe {
        try check("me")
        return SupportMe(anonymous: true, contactEmail: "saved@example.com", appName: "Demo")
    }

    func unread() async throws -> SupportUnread {
        unreadCalls += 1
        try check("unread")
        return unreadValue
    }

    func tickets(_ status: TicketListStatus) async throws -> [TicketSummary] {
        try check("tickets.\(status.rawValue)")
        switch status {
        case .open: return openTickets
        case .closed: return closedTickets
        case .all: return openTickets + closedTickets
        }
    }

    func ticket(_ number: Int) async throws -> TicketDetail {
        try check("ticket.\(number)")
        guard let detail else { throw SupportError.http(status: 404) }
        return detail
    }

    func createTicket(_ ticket: NewTicket) async throws -> TicketSummary {
        try check("create")
        created.append(ticket)
        return TicketSummary.make(77, stage: "new")
    }

    func comment(on number: Int, content: String, attachmentIDs: [Int]) async throws {
        try check("comment.\(number):\(content):\(attachmentIDs)")
        detail?.comments.append(SupportComment(id: 900, author: SupportPerson(id: 1, name: "", isAgent: false), content: content,
                                               attachments: [], createdAt: Date()))
    }

    func markRead(_ number: Int) async throws { try check("read.\(number)") }

    func csat(_ number: Int, score: Int) async throws {
        try check("csat.\(number).\(score)")
        detail?.hasCSAT = true
    }

    func close(_ number: Int) async throws {
        try check("close.\(number)")
        detail?.status = "closed"
        detail?.stage = "resolved"
    }

    func reopen(_ number: Int) async throws {
        try check("reopen.\(number)")
        detail?.status = "open"
    }

    func upload(_ file: UploadFile, ticket number: Int?) async throws -> Int {
        try check("upload")
        uploads.append((file, number))
        return 300 + uploads.count
    }

    func attachmentData(ticket number: Int, id: Int) async throws -> Data {
        try check("attachment")
        return Data()
    }

    func ideas() async throws -> [Idea] {
        try check("ideas")
        if let ideasError { throw ideasError }
        return ideaList
    }

    func similarIdeas(_ query: String) async throws -> [Idea] {
        try check("similar")
        similarQueries.append(query)
        return similarResult
    }

    func vote(_ id: Int, on: Bool) async throws -> VoteResult {
        try check("vote.\(id).\(on)")
        if failVotes { throw SupportError.http(status: 500) }
        let base = ideaList.first { $0.id == id }?.voteCount ?? similarResult.first { $0.id == id }?.voteCount ?? 0
        return VoteResult(voteCount: base + (on ? 10 : -10), voted: on)
    }

    func markIdeasSeen() async throws {
        seenCalls += 1
        try check("seen")
    }

    var deviceError: SupportError?
    var deviceGate: Gate?
    private(set) var registered: [PushDevice] = []
    private(set) var unregistered: [String] = []
    func set(deviceError: SupportError?) { self.deviceError = deviceError }
    func set(deviceGate: Gate?) { self.deviceGate = deviceGate }

    func registerDevice(_ device: PushDevice) async throws {
        try check("device")
        if let deviceGate { await deviceGate.pass() }
        if let deviceError { throw deviceError }
        registered.append(device)
    }

    func unregisterDevice(token: String) async throws {
        try check("undevice")
        unregistered.append(token)
    }
}

extension TicketSummary {
    static func make(_ number: Int, status: String = "open", stage: String = "waiting_response", unread: Int = 0,
                     at: Date? = nil, author: String? = "Sofi", fromReporter: Bool = false) -> TicketSummary {
        TicketSummary(number: number, title: "Ticket \(number)", type: "bug", status: status, stage: stage, unread: unread,
                      lastActivityAt: at, lastMessagePreview: "Reply \(number)", lastMessageAuthorName: author,
                      lastMessageFromReporter: fromReporter, roadmapItem: nil)
    }
}

/// Holds callers until the test opens it, so a request stays in flight for as long as the test needs.
actor Gate {
    private var isOpen = false
    private var arrivals = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func pass() async {
        arrivals += 1
        let ready = watchers.filter { $0.count <= arrivals }
        watchers.removeAll { $0.count <= arrivals }
        ready.forEach { $0.continuation.resume() }
        guard !isOpen else { return }
        await withCheckedContinuation { held.append($0) }
    }

    func arrived(_ count: Int) async {
        guard arrivals < count else { return }
        await withCheckedContinuation { watchers.append((count, $0)) }
    }

    func open() {
        isOpen = true
        held.forEach { $0.resume() }
        held = []
    }
}

/// Counts from a `@Sendable` closure.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func next() -> Int { lock.withLock { count += 1; return count } }
}

extension Idea {
    static func make(_ id: Int, _ title: String, status: IdeaStatus = .underReview, votes: Int = 0, voted: Bool = false,
                     mine: Bool = false, launchedAt: Date? = nil) -> Idea {
        Idea(id: id, title: title, description: "", status: status, voteCount: votes, voted: voted, mine: mine,
             launchedAt: launchedAt, launchedVersion: launchedAt == nil ? nil : "5.3")
    }
}

extension SupportContext {
    static let fixture = SupportContext(appName: "Fasting Timer", version: "5.3", build: "120", isAnonymous: true)
}
