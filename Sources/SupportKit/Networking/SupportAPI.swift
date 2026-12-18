import Foundation
import os

/// The support API (`/api/v1`) with a session bearer. A 401 mints a new session and retries once.
/// Endpoints the server may not have yet (`/me/unread`, `/roadmap/similar`, `/roadmap/seen`) fall back
/// to what exists.
struct SupportAPI: SupportBackend {
    let transport: HTTPTransport
    let auth: SessionAuthenticator
    private let ideasCache = IdeasCache()

    init(transport: HTTPTransport, auth: SessionAuthenticator) {
        self.transport = transport
        self.auth = auth
    }

    // MARK: Calls

    @discardableResult
    private func call(_ method: String, _ path: String, query: [URLQueryItem] = [], json: (any Encodable)? = nil) async throws -> Data {
        let token = try await auth.token()
        do {
            return try await transport.send(try transport.request(method, path, query: query, json: json, bearer: token))
        } catch SupportError.http(status: 401) {
            await auth.invalidate(token)
            let fresh = try await auth.token()
            return try await transport.send(try transport.request(method, path, query: query, json: json, bearer: fresh))
        }
    }

    private func get<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        try HTTPTransport.decode(type, from: try await call("GET", path, query: query))
    }

    // MARK: Me

    func me() async throws -> SupportMe {
        let me = try await get(MeDTO.self, "api/v1/me")
        return SupportMe(anonymous: me.anonymous ?? false, contactEmail: me.contactEmail, appName: me.app?["name"])
    }

    func unread() async throws -> SupportUnread {
        do {
            let reply = try await get(UnreadDTO.self, "api/v1/me/unread")
            let launches = reply.launches?.value ?? 0
            let replies = reply.tickets?.value ?? max(0, (reply.unread ?? 0) - launches)
            return SupportUnread(total: reply.unread ?? replies + launches, replies: replies, launches: launches)
        } catch SupportError.http(status: 404) {
            let all = try await tickets(.all)
            let replies = all.reduce(0) { $0 + max(0, $1.unread) }
            return SupportUnread(total: replies, replies: replies, launches: 0)
        }
    }

    // MARK: Tickets

    func tickets(_ status: TicketListStatus) async throws -> [TicketSummary] {
        let page = try await get(ItemsDTO<TicketDTO>.self, "api/v1/tickets", query: [
            URLQueryItem(name: "status", value: status.rawValue),
            URLQueryItem(name: "limit", value: "50")
        ])
        return (page.items ?? []).map(\.summary)
    }

    func ticket(_ number: Int) async throws -> TicketDetail {
        try await get(TicketDTO.self, "api/v1/tickets/\(number)").detail
    }

    func createTicket(_ ticket: NewTicket) async throws -> TicketSummary {
        let body = CreateTicketBody(
            title: ticket.title,
            description: ticket.description,
            type: ticket.kind.apiType,
            attachmentIDs: ticket.attachmentIDs.isEmpty ? nil : ticket.attachmentIDs,
            contactEmail: ticket.contactEmail,
            context: ticket.context
        )
        return try HTTPTransport.decode(TicketDTO.self, from: try await call("POST", "api/v1/tickets", json: body)).summary
    }

    func comment(on number: Int, content: String, attachmentIDs: [Int]) async throws {
        try await call("POST", "api/v1/tickets/\(number)/comments",
                       json: CommentBody(content: content, attachmentIDs: attachmentIDs.isEmpty ? nil : attachmentIDs))
    }

    func markRead(_ number: Int) async throws {
        try await call("POST", "api/v1/tickets/\(number)/read", json: EmptyBody())
    }

    func csat(_ number: Int, score: Int) async throws {
        try await call("POST", "api/v1/tickets/\(number)/csat", json: CSATBody(score: score, comment: nil))
    }

    func close(_ number: Int) async throws {
        try await call("POST", "api/v1/tickets/\(number)/close", json: ReasonBody(reason: nil))
    }

    func reopen(_ number: Int) async throws {
        try await call("POST", "api/v1/tickets/\(number)/reopen", json: ReasonBody(reason: nil))
    }

    // MARK: Attachments

    /// Reserves the attachment, then PUTs the bytes to the presigned URL with the headers it came with
    /// (never the session bearer: the URL is not ours).
    func upload(_ file: UploadFile, ticket number: Int?) async throws -> Int {
        let body = AttachmentBody(filename: file.filename, mimetype: file.mimetype, size: file.data.count, ticketNumber: number)
        let ticket = try HTTPTransport.decode(UploadDTO.self, from: try await call("POST", "api/v1/attachments", json: body))
        guard let target = URL(string: ticket.uploadUrl, relativeTo: transport.baseURL)?.absoluteURL,
              ["https", "http"].contains(target.scheme?.lowercased() ?? "") else {
            throw SupportError.invalidResponse
        }
        var put = URLRequest(url: target)
        put.httpMethod = "PUT"
        put.timeoutInterval = 60
        for (name, value) in ticket.uploadHeaders ?? [:] where name.lowercased() != "authorization" {
            put.setValue(value, forHTTPHeaderField: name)
        }
        if put.value(forHTTPHeaderField: "Content-Type") == nil {
            put.setValue(file.mimetype, forHTTPHeaderField: "Content-Type")
        }
        let response: URLResponse
        do {
            (_, response) = try await transport.session.upload(for: put, from: file.data)
        } catch let error as URLError {
            throw SupportError.transport(error.code)
        }
        guard let http = response as? HTTPURLResponse else { throw SupportError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw SupportError.http(status: http.statusCode) }
        return ticket.id
    }

    /// Asks for the presigned download link (`?format=json`) and fetches it without the bearer.
    func attachmentData(ticket number: Int, id: Int) async throws -> Data {
        let link = try await get(URLDTO.self, "api/v1/tickets/\(number)/attachments/\(id)",
                                 query: [URLQueryItem(name: "format", value: "json")])
        guard let url = URL(string: link.url, relativeTo: transport.baseURL)?.absoluteURL else { throw SupportError.invalidResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        return try await transport.send(request)
    }

    // MARK: Ideas

    func ideas() async throws -> [Idea] {
        let page = try await get(ItemsDTO<IdeaDTO>.self, "api/v1/roadmap", query: [URLQueryItem(name: "limit", value: "100")])
        let list = (page.items ?? []).compactMap(\.model)
        await ideasCache.store(list)
        return list
    }

    func similarIdeas(_ query: String) async throws -> [Idea] {
        do {
            let page = try await get(ItemsDTO<IdeaDTO>.self, "api/v1/roadmap/similar", query: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "limit", value: "5")
            ])
            return (page.items ?? []).compactMap(\.model)
        } catch SupportError.http(status: 404) {
            let all: [Idea]
            if let cached = await ideasCache.fresh() {
                all = cached
            } else {
                all = try await ideas()
            }
            return IdeaMatcher.similar(to: query, in: all.filter { $0.status != .shipped })
        }
    }

    func vote(_ id: Int, on: Bool) async throws -> VoteResult {
        let data = try await call(on ? "POST" : "DELETE", "api/v1/roadmap/\(id)/vote")
        await ideasCache.invalidate()
        guard let result = try HTTPTransport.decode(IdeaDTO.self, from: data).vote else { throw SupportError.invalidResponse }
        return result
    }

    func markIdeasSeen() async throws {
        do {
            try await call("POST", "api/v1/roadmap/seen", json: EmptyBody())
        } catch SupportError.http(status: 404) {
            // Older server: nothing to mark.
        }
    }

    // MARK: Push

    /// `POST /me/devices`. A 422 means the server won't take this token (`topic_not_allowed`, bad token).
    func registerDevice(_ device: PushDevice) async throws {
        try await call("POST", "api/v1/me/devices", json: DeviceBody(device))
    }

    /// `DELETE /me/devices/:token`. Idempotent on the server.
    func unregisterDevice(token: String) async throws {
        try await call("DELETE", "api/v1/me/devices/\(token)")
    }
}

/// The last ideas list, for local "similar" matching while the person types (one minute).
actor IdeasCache {
    private var ideas: [Idea]?
    private var storedAt = Date.distantPast

    func store(_ list: [Idea]) {
        ideas = list
        storedAt = Date()
    }

    func fresh() -> [Idea]? {
        Date().timeIntervalSince(storedAt) < 60 ? ideas : nil
    }

    func invalidate() {
        ideas = nil
    }
}
