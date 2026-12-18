import Foundation
import UIKit
import Testing
@_spi(Demo) @testable import SupportKit

private let apiBase = URL(string: "https://api.soporte.fichai.com")!
private let deviceID = "5b7a1f0e-1111-4222-8333-944455556666"
private let nativeSession = #"{"session_token":"sps_A","expires_at":1893456000,"locale":"en","country":"US"}"#

/// Everything that goes through `MockURLProtocol` (one shared handler), so serialized.
@Suite("Support API", .serialized)
struct NetworkTests {

    init() { MockURLProtocol.reset() }

    private func transport() -> HTTPTransport {
        HTTPTransport(baseURL: apiBase, session: MockURLProtocol.makeSession(), userAgent: "SupportKit/test (demo)")
    }

    private func api(
        source: SessionAuthenticator.Source? = nil,
        store: any SessionStore = InMemorySessionStore(),
        purchaser: String? = nil
    ) -> SupportAPI {
        let transport = transport()
        let body: @Sendable () -> SupportSessionRequest = { SupportSessionRequest(deviceID: deviceID, info: .fixture, purchaserID: purchaser) }
        let auth = SessionAuthenticator(
            source: source ?? .anonymous(publicKey: "spp_TEST", body: body),
            transport: transport,
            environment: .production,
            store: store
        )
        return SupportAPI(transport: transport, auth: auth)
    }

    private func json(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Sessions

    @Test func aNativeSessionIsMintedOnceAndUsedAsTheBearer() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/me/unread": { _ in (200, #"{"unread":3,"tickets":2,"launches":1}"#) }
        ])
        let api = api()
        let first = try await api.unread()
        _ = try await api.unread()

        #expect(first == SupportUnread(total: 3, replies: 2, launches: 1))
        let mint = MockURLProtocol.requests("POST", "/api/v1/public/sessions")
        #expect(mint.count == 1)
        #expect(mint[0].value(forHTTPHeaderField: "Authorization") == "Bearer spp_TEST")
        let body = try json(mint[0])
        #expect(body["client"] as? String == "native")
        #expect(body["device_id"] as? String == deviceID)
        let reads = MockURLProtocol.requests("GET", "/api/v1/me/unread")
        #expect(reads.count == 2)
        #expect(reads.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer sps_A" })
        #expect(reads[0].value(forHTTPHeaderField: "User-Agent") == "SupportKit/test (demo)")
    }

    @Test func aServerThatStillAnswersWithALinkIsExchanged() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, #"{"url":"https://soporte.fichai.com/sso?app=demo&token=spl_1","expires_at":"2026-12-18T12:51:42.251809063Z"}"#) },
            "POST /api/v1/sessions/exchange": { _ in (200, #"{"session_token":"sps_B","expires_at":"2026-12-18T20:50:51.810786286Z","anonymous":true}"#) },
            "GET /api/v1/tickets": { _ in (200, #"{"items":[],"total":0}"#) }
        ])
        let store = InMemorySessionStore()
        _ = try await api(store: store).tickets(.open)

        let exchange = try #require(MockURLProtocol.requests("POST", "/api/v1/sessions/exchange").first)
        #expect(exchange.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try json(exchange)["token"] as? String == "spl_1")
        let list = try #require(MockURLProtocol.requests("GET", "/api/v1/tickets").first)
        #expect(list.value(forHTTPHeaderField: "Authorization") == "Bearer sps_B")
        #expect(list.url?.query?.contains("status=open") == true)
        #expect(store.load()?.token == "sps_B")
        #expect(store.load()?.expiresAt != nil)
    }

    @Test func aLinkOutsideTheSupportHostIsNeverExchanged() async {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, #"{"url":"https://evil.example.com/sso?token=spl_x"}"#) }
        ])
        await #expect(throws: SupportError.untrustedURL) { try await api().me() }
        #expect(MockURLProtocol.requests("POST", "/api/v1/sessions/exchange").isEmpty)
    }

    @Test func a401MintsANewSessionAndRetriesOnce() async throws {
        let minted = Counter()
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, #"{"session_token":"sps_\#(minted.next())","expires_at":1893456000}"#) },
            "GET /api/v1/me": { request in
                request.value(forHTTPHeaderField: "Authorization") == "Bearer sps_2"
                    ? (200, #"{"anonymous":true,"contact_email":"a@b.co","app":{"name":"Fasting Timer","slug":"fasting-timer"}}"#)
                    : (401, #"{"code":"unauthorized"}"#)
            }
        ])
        let me = try await api().me()
        #expect(me == SupportMe(anonymous: true, contactEmail: "a@b.co", appName: "Fasting Timer"))
        #expect(minted.value == 2)
        #expect(MockURLProtocol.requests("GET", "/api/v1/me").count == 2)
    }

    @Test func aStoredSessionIsReusedUntilTheDeviceDataChanges() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/tickets/5/read": { _ in (204, "") }
        ])
        let fingerprint = SupportSessionRequest(deviceID: deviceID, info: .fixture).fingerprint
        let store = InMemorySessionStore(StoredSession(token: "sps_STORED", expiresAt: Date().addingTimeInterval(3600), fingerprint: fingerprint))

        try await api(store: store).markRead(5)
        #expect(MockURLProtocol.requests("POST", "/api/v1/public/sessions").isEmpty)
        #expect(MockURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer sps_STORED")

        try await api(store: store, purchaser: "rc-1").markRead(5)
        #expect(MockURLProtocol.requests("POST", "/api/v1/public/sessions").count == 1)
        #expect(store.load()?.token == "sps_A")
    }

    @Test func aSessionAboutToExpireIsReplaced() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/tickets/5/read": { _ in (204, "") }
        ])
        let fingerprint = SupportSessionRequest(deviceID: deviceID, info: .fixture).fingerprint
        let store = InMemorySessionStore(StoredSession(token: "sps_OLD", expiresAt: Date().addingTimeInterval(60), fingerprint: fingerprint))
        try await api(store: store).markRead(5)
        #expect(MockURLProtocol.requests("POST", "/api/v1/public/sessions").count == 1)
    }

    @Test func theAccountsProviderRunsAgainAfterA401() async throws {
        let calls = Counter()
        MockURLProtocol.route([
            "GET /api/v1/me": { request in
                request.value(forHTTPHeaderField: "Authorization") == "Bearer sps_wip_2" ? (200, #"{"anonymous":false}"#) : (401, "{}")
            }
        ])
        let api = api(source: .token({ "sps_wip_\(calls.next())" }))
        #expect(try await api.me().anonymous == false)
        #expect(calls.value == 2)
    }

    @Test func theLegacyAccountsLinkIsExchanged() async throws {
        MockURLProtocol.route([
            "POST /api/v1/sessions/exchange": { _ in (200, #"{"session_token":"sps_W"}"#) },
            "GET /api/v1/me": { _ in (200, #"{"anonymous":false}"#) }
        ])
        let link = URL(string: "https://soporte.fichai.com/sso?app=wip&token=spl_wip")!
        _ = try await api(source: .link({ link })).me()
        #expect(MockURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer sps_W")
    }

    @Test(arguments: [403, 429, 500])
    func httpErrorsKeepTheStatus(status: Int) async {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/me": { _ in (status, #"{"code":"x"}"#) }
        ])
        await #expect(throws: SupportError.http(status: status)) { try await api().me() }
    }

    @Test func transportFailuresKeepTheURLErrorCode() async {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: SupportError.transport(.notConnectedToInternet)) { try await api().me() }
    }

    // MARK: Tickets

    @Test func theTicketListReadsTheCurrentAndTheNativeShapes() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/tickets": { _ in (200, """
            {"items":[
              {"number":12,"title":"Old shape","type":"bug","status":"open","stage":"waiting_response","unread_count":2,
               "updated_at":"2026-12-10T10:00:00Z",
               "last_message":{"author_name":"Sofi","excerpt":"Try again?","is_from_reporter":false,"created_at":"2026-12-11T10:00:00.5Z"}},
              {"number":13,"title":"Native shape","type":"feature","status":"open","stage":"saved_as_suggestion","unread":true,
               "unread_count":1,"last_activity_at":"2026-12-12T10:00:00.123456Z","last_message_preview":"Planned!",
               "last_message_author_name":"Lucas","roadmap_item":{"id":4,"title":"Dark mode","status":"planned","vote_count":41}},
              {"number":14,"title":"Bool only","status":"closed","unread":false}
            ],"total":3}
            """) }
        ])
        let list = try await api().tickets(.open)
        #expect(list.count == 3)
        #expect(list[0].unread == 2)
        #expect(list[0].lastMessagePreview == "Try again?")
        #expect(list[0].lastMessageAuthorName == "Sofi")
        #expect(list[0].lastMessageFromReporter == false)
        #expect(list[0].lastActivityAt == SupportDates.parse("2026-12-11T10:00:00.5Z"))
        #expect(list[1].unread == 1)
        #expect(list[1].roadmapItem == LinkedIdea(id: 4, title: "Dark mode", status: .planned, voteCount: 41))
        #expect(list[1].lastActivityAt != nil)
        #expect(list[2].unread == 0)
        #expect(list[2].isOpen == false)
    }

    @Test func theDetailKeepsOnlyPublicMessages() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/tickets/12": { _ in (200, """
            {"number":12,"title":"Timer","description":"It stopped","type":"bug","status":"open","stage":"resolved",
             "created_at":"2026-12-10T10:00:00Z","reporter":{"id":1,"name":"Anónimo","is_agent":false},
             "attachments":[{"id":5,"filename":"a.jpg","mimetype":"image/jpeg","size":10}],
             "comments":[
               {"id":1,"author":{"id":2,"name":"Sofi","is_agent":true},"content":"Fixed","kind":"message","is_internal":false,
                "attachments":[],"created_at":"2026-12-11T10:00:00Z"},
               {"id":2,"author":{"id":2,"name":"Sofi","is_agent":true},"content":"note","kind":"message","is_internal":true},
               {"id":3,"content":"triage","kind":"triage"}
             ],
             "csat_eligible":true,"csat":null,"can_reopen":false}
            """) }
        ])
        let detail = try await api().ticket(12)
        #expect(detail.comments.map(\.id) == [1])
        #expect(detail.comments[0].author?.isAgent == true)
        #expect(detail.attachments.first?.isImage == true)
        #expect(detail.csatEligible)
        #expect(!detail.hasCSAT)
        #expect(detail.stage == "resolved")
    }

    @Test func creatingATicketSendsTheContractBody() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/tickets": { _ in (201, #"{"number":81,"title":"Dark mode","status":"open"}"#) }
        ])
        let ticket = try await api().createTicket(NewTicket(
            kind: .idea, title: "Dark mode", description: "Dark mode for the widget", attachmentIDs: [3], contactEmail: "a@b.co"))
        #expect(ticket.number == 81)
        let body = try json(try #require(MockURLProtocol.requests("POST", "/api/v1/tickets").first))
        #expect(body["type"] as? String == "feature")
        #expect(body["title"] as? String == "Dark mode")
        #expect(body["description"] as? String == "Dark mode for the widget")
        #expect(body["attachment_ids"] as? [Int] == [3])
        #expect(body["contact_email"] as? String == "a@b.co")
    }

    @Test func aCommentGoesAsContent() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/tickets/12/comments": { _ in (201, #"{"id":9}"#) },
            "POST /api/v1/tickets/12/csat": { _ in (201, #"{"score":3}"#) },
            "POST /api/v1/tickets/12/close": { _ in (200, #"{"number":12}"#) }
        ])
        let api = api()
        try await api.comment(on: 12, content: "Thanks", attachmentIDs: [])
        try await api.csat(12, score: 3)
        try await api.close(12)
        let comment = try json(try #require(MockURLProtocol.requests("POST", "/api/v1/tickets/12/comments").first))
        #expect(comment["content"] as? String == "Thanks")
        #expect(comment["attachment_ids"] == nil)
        #expect(try json(try #require(MockURLProtocol.requests("POST", "/api/v1/tickets/12/csat").first))["score"] as? Int == 3)
    }

    // MARK: Attachments

    @Test func anUploadReservesThenPutsWithThePresignedHeadersOnly() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/attachments": { _ in (201, #"{"id":77,"upload_url":"https://bucket.example.com/k/photo.jpg?sig=1","upload_headers":{"Content-Type":"image/jpeg","X-Amz-Acl":"private"},"expires_at":"2026-12-18T13:00:00Z"}"#) },
            "PUT /k/photo.jpg": { _ in (200, "") }
        ])
        let id = try await api().upload(UploadFile(data: Data([1, 2, 3]), filename: "photo.jpg", mimetype: "image/jpeg"), ticket: 12)
        #expect(id == 77)
        let reserve = try json(try #require(MockURLProtocol.requests("POST", "/api/v1/attachments").first))
        #expect(reserve["filename"] as? String == "photo.jpg")
        #expect(reserve["mimetype"] as? String == "image/jpeg")
        #expect(reserve["size"] as? Int == 3)
        #expect(reserve["ticket_number"] as? Int == 12)
        let put = try #require(MockURLProtocol.requests("PUT", "/k/photo.jpg").first)
        #expect(put.url?.host == "bucket.example.com")
        #expect(put.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(put.value(forHTTPHeaderField: "X-Amz-Acl") == "private")
        #expect(put.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
    }

    @Test func anAttachmentIsDownloadedFromItsSignedLink() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/tickets/12/attachments/5": { _ in (200, #"{"url":"https://files.example.com/a.jpg?sig=2"}"#) },
            "GET /a.jpg": { _ in (200, "JPEG") }
        ])
        let data = try await api().attachmentData(ticket: 12, id: 5)
        #expect(data == Data("JPEG".utf8))
        let link = try #require(MockURLProtocol.requests("GET", "/api/v1/tickets/12/attachments/5").first)
        #expect(link.url?.query == "format=json")
        #expect(MockURLProtocol.requests("GET", "/a.jpg").first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    // MARK: Ideas

    private let roadmapJSON = """
    {"items":[
      {"id":1,"title":"Apple Health sync","description":"","status":"in_progress","vote_count":128,"has_voted":false},
      {"id":2,"title":"Dark mode for the widget","description":"Lock screen","status":"planned","vote_count":41,"voted":true,"mine":true},
      {"id":4,"title":"Reminders","status":"launched","vote_count":87,"voted":true,"launched_at":"2026-12-01T00:00:00Z","launched_version":"5.3"},
      {"id":5,"title":"Something new","status":"brand_new_status","vote_count":1}
    ],"next_cursor":null}
    """

    @Test func ideasReadBothVoteNamesAndUnknownStatuses() async throws {
        let json = roadmapJSON
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/roadmap": { _ in (200, json) }
        ])
        let ideas = try await api().ideas()
        #expect(ideas.map(\.status) == [.inProgress, .planned, .shipped, .underReview])
        #expect(ideas[1].voted && ideas[1].mine)
        #expect(ideas[2].launchedVersion == "5.3")
        #expect(ideas[2].launchedAt != nil)
    }

    @Test func similarIdeasFallBackToLocalMatchingOnAnOlderServer() async throws {
        let json = roadmapJSON
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/roadmap": { _ in (200, json) }
        ])
        let found = try await api().similarIdeas("a dark widget please")
        #expect(found.map(\.id) == [2])
        #expect(MockURLProtocol.requests("GET", "/api/v1/roadmap/similar").count == 1)
    }

    @Test func similarIdeasUseTheServerWhenItHasThem() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/roadmap/similar": { _ in (200, #"{"items":[{"id":9,"title":"Server match","status":"upcoming","vote_count":3}]}"#) }
        ])
        let found = try await api().similarIdeas("dark")
        #expect(found.map(\.id) == [9])
        let sent = try #require(MockURLProtocol.requests("GET", "/api/v1/roadmap/similar").first)
        #expect(sent.url?.query?.contains("q=dark") == true)
        #expect(sent.url?.query?.contains("limit=5") == true)
    }

    @Test func aVoteReadsTheFullItemOrTheShortAnswer() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/roadmap/2/vote": { _ in (200, #"{"id":2,"title":"Dark mode","status":"planned","vote_count":42,"voted":true}"#) },
            "DELETE /api/v1/roadmap/2/vote": { _ in (200, #"{"vote_count":41,"has_voted":false}"#) }
        ])
        let api = api()
        #expect(try await api.vote(2, on: true) == VoteResult(voteCount: 42, voted: true))
        #expect(try await api.vote(2, on: false) == VoteResult(voteCount: 41, voted: false))
    }

    @Test func seenAndUnreadWorkOnAnOlderServer() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/tickets": { _ in (200, #"{"items":[{"number":1,"unread_count":2},{"number":2,"unread_count":1},{"number":3,"unread_count":0}]}"#) }
        ])
        let api = api()
        try await api.markIdeasSeen()
        #expect(try await api.unread() == SupportUnread(total: 3, replies: 3, launches: 0))
        #expect(MockURLProtocol.requests("GET", "/api/v1/tickets").first?.url?.query?.contains("status=all") == true)
    }

    // MARK: 0.3

    @Test func aDeviceIsRegisteredWithTheContractBody() async throws {
        let token = String(repeating: "ab", count: 32)
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/me/devices": { _ in (200, #"{"id":7}"#) },
            "DELETE /api/v1/me/devices/\(token)": { _ in (204, "") }
        ])
        let api = api()
        try await api.registerDevice(PushDevice(token: token, topic: "Endurace.FastingTimer", environment: .sandbox,
                                                locale: "es-AR", appVersion: "5.5"))
        try await api.unregisterDevice(token: token)
        let sent = try #require(MockURLProtocol.requests("POST", "/api/v1/me/devices").first)
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer sps_A")
        let body = try json(sent)
        #expect(body["token"] as? String == token)
        #expect(body["topic"] as? String == "Endurace.FastingTimer")
        #expect(body["environment"] as? String == "sandbox")
        #expect(body["platform"] as? String == "ios")
        #expect(body["locale"] as? String == "es-AR")
        #expect(body["app_version"] as? String == "5.5")
        #expect(MockURLProtocol.requests("DELETE", "/api/v1/me/devices/\(token)").count == 1)
    }

    @Test func aRefusedTopicSurfacesAs422() async {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/me/devices": { _ in (422, #"{"code":"topic_not_allowed"}"#) }
        ])
        await #expect(throws: SupportError.http(status: 422)) {
            try await api().registerDevice(PushDevice(token: "ab", topic: "x", environment: .production, locale: nil, appVersion: nil))
        }
    }

    @Test func aTicketCarriesItsContext() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "POST /api/v1/tickets": { _ in (201, #"{"number":82}"#) }
        ])
        _ = try await api().createTicket(NewTicket(kind: .question, title: "Too expensive", description: "Too expensive",
                                                   attachmentIDs: [], contactEmail: nil,
                                                   context: ["source": "helpful_prompt", "reason": "too_expensive"]))
        let body = try json(try #require(MockURLProtocol.requests("POST", "/api/v1/tickets").first))
        #expect(body["type"] as? String == "support")
        #expect(body["context"] as? [String: String] == ["source": "helpful_prompt", "reason": "too_expensive"])
        #expect(body["attachment_ids"] == nil)
    }

    @Test func aShippedIdeaKeepsOnlyAnHTTPSReleaseLink() async throws {
        MockURLProtocol.route([
            "POST /api/v1/public/sessions": { _ in (201, nativeSession) },
            "GET /api/v1/roadmap": { _ in (200, #"{"items":[{"id":1,"status":"launched","release_url":"https://example.com/n"},{"id":2,"status":"launched","release_url":"javascript:x"}]}"#) }
        ])
        let ideas = try await api().ideas()
        #expect(ideas[0].releaseURL?.absoluteString == "https://example.com/n")
        #expect(ideas[1].releaseURL == nil)
    }
}

@Suite("SupportKit entry point", .serialized)
@MainActor
struct EntryPointTests {

    @Test func unreadIsZeroWhenNotConfigured() async {
        SupportKit.reset()
        SupportCenter.shared.reset()
        #expect(!SupportKit.isConfigured)
        #expect(await SupportKit.unreadCount() == 0)
    }

    @Test func theDemoFeedsTheBadge() async {
        SupportKit.configureDemo()
        defer { SupportKit.reset() }
        #expect(SupportKit.isConfigured)
        #expect(SupportKit.appSlug == "demo")
        #expect(await SupportKit.unreadCount() == 2)
    }

    @Test func thePurchaserGoesIntoTheNextSessionBody() {
        SupportKit.configure(appSlug: "fasting", publicKey: "spp_TEST")
        defer { SupportKit.reset() }
        let identity = DeviceIdentity(store: InMemoryDeviceIDStore(deviceID))
        let before = SupportKit.anonymousSessionBody(identity: identity, info: .fixture)
        SupportKit.setPurchaser(id: "rc-1", entitlements: ["premium"])
        let after = SupportKit.anonymousSessionBody(identity: identity, info: .fixture)
        #expect(before.purchaserID == nil)
        #expect(after.purchaserID == "rc-1")
        #expect(after.entitlements == ["premium"])
        #expect(before.fingerprint != after.fingerprint)
    }

    @Test func quickActionsRouteOnlyOurs() {
        #expect(SupportQuickAction(rawValue: "supportkit.feedback")?.destination == .problem)
        #expect(SupportQuickAction(rawValue: "supportkit.idea")?.destination == .idea)
        #expect(!SupportKit.handle(shortcutItem: UIApplicationShortcutItem(type: "com.app.other", localizedTitle: "Other")))
        #expect(SupportQuickAction.sendFeedback.shortcutItem.localizedTitle == "Send feedback")
    }
}
