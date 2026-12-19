import Foundation
import Testing
import UserNotifications
@testable import SupportKit

private func defaults() -> UserDefaults {
    let name = "SupportKitTests.\(UUID().uuidString)"
    let store = UserDefaults(suiteName: name)!
    store.removePersistentDomain(forName: name)
    return store
}

/// Permission and APNs, with knobs.
final class FakeAuthorization: PushAuthorizing, @unchecked Sendable {
    private let lock = NSLock()
    private var current: UNAuthorizationStatus
    private let grants: Bool
    private(set) var requests = 0
    private(set) var registrations = 0

    init(_ status: UNAuthorizationStatus, grants: Bool = true) {
        current = status
        self.grants = grants
    }

    func status() async -> UNAuthorizationStatus { lock.withLock { current } }

    func request() async -> Bool {
        lock.withLock {
            requests += 1
            current = grants ? .authorized : .denied
            return grants
        }
    }

    @MainActor func registerForRemoteNotifications() { lock.withLock { registrations += 1 } }
}

@Suite("Push")
@MainActor
struct PushTests {
    private func center(_ auth: FakeAuthorization, backend: FakeBackend, defaults: UserDefaults,
                        locale: String = "en", appSlug: String = "fasting-timer",
                        now: @escaping () -> Date = { Date() }) -> SupportPushCenter {
        SupportPushCenter(defaults: defaults, authorization: auth, backend: { backend }, appSlug: { appSlug },
                          device: { PushDevice(token: $0, topic: "Endurace.FastingTimer", environment: .production,
                                               locale: locale, appVersion: "5.5") },
                          now: now, promptDelay: .zero)
    }

    @Test func permissionIsAskedOnlyAfterATicketOrAVote() async {
        let auth = FakeAuthorization(.notDetermined)
        let push = center(auth, backend: FakeBackend(), defaults: defaults())
        push.enable(installDelegate: false)
        await push.registerIfAllowed()
        #expect(auth.requests == 0)
        #expect(auth.registrations == 0)

        await push.engaged(prompt: false)
        #expect(auth.requests == 0)

        await push.engaged(prompt: true)
        #expect(auth.requests == 1)
        #expect(auth.registrations == 1)
    }

    @Test func nothingHappensUntilTheAppEnablesPush() async {
        let auth = FakeAuthorization(.notDetermined)
        let push = center(auth, backend: FakeBackend(), defaults: defaults())
        await push.engaged(prompt: true)
        #expect(auth.requests == 0)
        #expect(push.isEngaged)
    }

    @Test func alreadyAllowedRegistersAtLaunchWithoutAsking() async {
        let auth = FakeAuthorization(.authorized)
        let push = center(auth, backend: FakeBackend(), defaults: defaults())
        push.enable(installDelegate: false)
        await push.registerIfAllowed()
        #expect(auth.registrations >= 1)
        #expect(auth.requests == 0)
    }

    @Test func aDeniedPermissionIsNeverAskedAgain() async {
        let auth = FakeAuthorization(.denied)
        let push = center(auth, backend: FakeBackend(), defaults: defaults())
        push.enable(installDelegate: false)
        await push.engaged(prompt: true)
        #expect(auth.requests == 0)
        #expect(auth.registrations == 0)
    }

    @Test func theTokenWaitsForEngagementThenRegistersOnce() async {
        let backend = FakeBackend()
        let store = defaults()
        let push = center(FakeAuthorization(.authorized), backend: backend, defaults: store)
        push.enable(installDelegate: false)
        await push.received(token: Data([0xAB, 0x01])).value
        #expect(await backend.registered.isEmpty)

        await push.engaged(prompt: true)
        await push.sync()
        let registered = await backend.registered
        #expect(registered.count == 1)
        #expect(registered.first?.token == "ab01")
        #expect(registered.first?.topic == "Endurace.FastingTimer")
    }

    @Test func aNewTokenReplacesTheOldOne() async {
        let backend = FakeBackend()
        let store = defaults()
        let push = center(FakeAuthorization(.authorized), backend: backend, defaults: store)
        push.enable(installDelegate: false)
        await push.engaged(prompt: false)
        await push.received(token: Data([0x01])).value
        await push.received(token: Data([0x02])).value
        #expect(await backend.registered.map(\.token) == ["01", "02"])
        #expect(await backend.unregistered == ["01"])
    }

    @Test func aChangedLanguageRegistersAgainAndOldRegistrationsRefreshMonthly() async {
        let backend = FakeBackend()
        let store = defaults()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = center(FakeAuthorization(.authorized), backend: backend, defaults: store, now: { now })
        first.enable(installDelegate: false)
        await first.engaged(prompt: false)
        await first.received(token: Data([0x0A])).value
        await first.sync()
        #expect(await backend.registered.count == 1)

        let spanish = center(FakeAuthorization(.authorized), backend: backend, defaults: store, locale: "es-AR", now: { now })
        await spanish.sync()
        #expect(await backend.registered.count == 2)

        now = now.addingTimeInterval(31 * 86_400)
        await spanish.sync()
        #expect(await backend.registered.count == 3)
    }

    @Test func aRefusedTokenIsNotSentAgain() async {
        let backend = FakeBackend()
        await backend.set(deviceError: .http(status: 422))
        let push = center(FakeAuthorization(.authorized), backend: backend, defaults: defaults())
        push.enable(installDelegate: false)
        await push.engaged(prompt: false)
        await push.received(token: Data([0x0B])).value
        await push.sync()
        #expect(await backend.calls.filter { $0 == "device" }.count == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func overlappingRegistrationsQueueInsteadOfSpinning() async {
        let backend = FakeBackend()
        let gate = Gate()
        await backend.set(deviceGate: gate)
        let push = center(FakeAuthorization(.authorized), backend: backend, defaults: defaults())
        push.enable(installDelegate: false)
        await push.engaged(prompt: false)

        let first = push.received(token: Data([0x01]))
        await gate.arrived(1)
        let second = push.received(token: Data([0x02]))
        let third = Task { await push.sync() }
        await gate.open()
        await first.value
        await second.value
        await third.value

        #expect(await backend.registered.map(\.token) == ["01", "02"])
        #expect(await backend.unregistered == ["01"])
        #expect(await backend.calls.filter { $0 == "device" }.count == 2)

        await push.sync()
        #expect(await backend.calls.filter { $0 == "device" }.count == 2)
    }

    @Test func anotherAppSlugRegistersAgain() async {
        let backend = FakeBackend()
        let store = defaults()
        let fasting = center(FakeAuthorization(.authorized), backend: backend, defaults: store)
        fasting.enable(installDelegate: false)
        await fasting.engaged(prompt: false)
        await fasting.received(token: Data([0x0C])).value
        await fasting.sync()
        #expect(await backend.registered.count == 1)

        await center(FakeAuthorization(.authorized), backend: backend, defaults: store, appSlug: "water").sync()
        #expect(await backend.registered.count == 2)
    }

    @Test func payloadsFollowTheServerContract() {
        #expect(SupportPushPayload(userInfo: ["aps": [:], "support": ["kind": "ticket_reply", "app": "fasting-timer",
                                                                       "ticket_number": 1042, "comment_id": 9]]) == .ticketReply(number: 1042))
        #expect(SupportPushPayload(userInfo: ["support": ["kind": "idea_launched", "roadmap_item_id": NSNumber(value: 31)]])
            == .ideaLaunched(id: 31))
        #expect(SupportPushPayload(userInfo: ["support": ["kind": "something_new"]]) == .other(kind: "something_new"))
        #expect(SupportPushPayload(userInfo: ["aps": ["alert": "Your fast is over"]]) == nil)
        #expect(!SupportKit.isSupportNotification(["fast": "end"]))
        #expect(SupportKit.isSupportNotification(["support": ["kind": "ticket_reply", "ticket_number": "7"]]))
    }

    @Test func theEnvironmentComesFromTheProvisioningProfile() {
        func profile(_ aps: String?) -> Data {
            let entitlements = aps.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
            let xml = """
            <?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" \
            "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>Entitlements</key>\
            <dict>\(entitlements)</dict></dict></plist>
            """
            return Data([0x30, 0x82, 0x01]) + Data(xml.utf8) + Data([0x00, 0xA0])
        }
        #expect(PushEnvironmentDetector.environment(fromProvision: profile("development")) == .sandbox)
        #expect(PushEnvironmentDetector.environment(fromProvision: profile("production")) == .production)
        #expect(PushEnvironmentDetector.environment(fromProvision: profile(nil)) == .production)
        #expect(PushEnvironmentDetector.environment(fromProvision: nil) == .production)
    }
}

@Suite("What's new")
struct WhatsNewTests {
    private let day: TimeInterval = 86_400

    private func shipped(_ id: Int, version: String?, voted: Bool = true, daysAgo: Double) -> Idea {
        Idea(id: id, title: "Idea \(id)", description: "", status: .shipped, voteCount: 10, voted: voted, mine: false,
             launchedAt: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * day), launchedVersion: version)
    }

    @Test func showsTheNewestVotedLaunchesTheServerCounts() {
        let ideas = [shipped(1, version: "5.4", daysAgo: 30), shipped(2, version: "5.5", daysAgo: 1),
                     shipped(3, version: "5.5", voted: false, daysAgo: 0), Idea.make(4, "Planned", status: .planned, voted: true)]
        let result = WhatsNewPolicy.pending(ideas: ideas, launches: 1, appVersion: "5.5", seen: [])
        #expect(result.ideas.map(\.id) == [2])
        #expect(result.coversAllLaunches)
    }

    @Test func nothingWithoutUnseenLaunches() {
        let result = WhatsNewPolicy.pending(ideas: [shipped(1, version: "5.5", daysAgo: 1)], launches: 0, appVersion: "5.5", seen: [])
        #expect(result.ideas.isEmpty)
    }

    @Test func aLaunchInANewerVersionWaitsForTheUpdate() {
        let ideas = [shipped(1, version: "5.6", daysAgo: 0), shipped(2, version: "5.5", daysAgo: 2)]
        let result = WhatsNewPolicy.pending(ideas: ideas, launches: 2, appVersion: "5.5", seen: [])
        #expect(result.ideas.map(\.id) == [2])
        #expect(!result.coversAllLaunches)
        #expect(WhatsNewPolicy.pending(ideas: ideas, launches: 2, appVersion: "5.6.1", seen: []).ideas.map(\.id) == [1, 2])
    }

    @Test func ideasShownOnThisDeviceDontShowAgain() {
        let ideas = [shipped(1, version: nil, daysAgo: 0)]
        #expect(WhatsNewPolicy.pending(ideas: ideas, launches: 1, appVersion: "5.5", seen: [1]).ideas.isEmpty)
    }

    @Test func versionsCompareByNumber() {
        #expect(WhatsNewPolicy.compare("5.10", "5.9") == .orderedDescending)
        #expect(WhatsNewPolicy.compare("5.6", "5.6.0") == .orderedSame)
        #expect(WhatsNewPolicy.compare("5.5", "5.6") == .orderedAscending)
        #expect(WhatsNewPolicy.isAvailable(shipped(1, version: " ", daysAgo: 0), in: "1.0"))
    }

    @Test func theStoreKeepsTheLastHundred() {
        let store = WhatsNewStore(defaults: defaults())
        store.markSeen(Array(1...120))
        #expect(store.seen.count == 100)
        #expect(store.seen.contains(120) && !store.seen.contains(1))
    }

    @Test @MainActor func finishingMarksTheServerOnlyWhenEverythingWasShown() async {
        let backend = FakeBackend()
        let store = WhatsNewStore(defaults: defaults())
        let idea = shipped(1, version: "5.5", daysAgo: 0)
        await WhatsNewChecker.finish(.init(ideas: [idea], coversAllLaunches: false), backend: backend, store: store)
        #expect(await backend.seenCalls == 0)
        #expect(store.seen == [1])
        await WhatsNewChecker.finish(.init(ideas: [idea], coversAllLaunches: true), backend: backend, store: store)
        #expect(await backend.seenCalls == 1)
    }
}

@Suite("Feedback card and review request")
struct HelpfulPromptTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let rules = SupportHelpfulPromptRules()
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func store(moments: Int, firstSession: String = "install") -> HelpfulPromptStore {
        let store = HelpfulPromptStore(defaults: defaults())
        store.noteSession(firstSession)
        for _ in 0..<moments { store.recordMoment() }
        return store
    }

    @Test func needsThreeMoments() {
        #expect(!store(moments: 2).isEligible(rules: rules, version: "5.5", now: now, session: "later", calendar: utc))
        #expect(store(moments: 3).isEligible(rules: rules, version: "5.5", now: now, session: "later", calendar: utc))
    }

    @Test func neverInTheFirstSession() {
        let first = store(moments: 5)
        #expect(!first.isEligible(rules: rules, version: "5.5", now: now, session: "install", calendar: utc))
        let relaxed = SupportHelpfulPromptRules(skipsFirstSession: false)
        #expect(first.isEligible(rules: relaxed, version: "5.5", now: now, session: "install", calendar: utc))
    }

    @Test func oncePerVersionAndEveryNinetyDays() {
        let store = store(moments: 3)
        store.markShown(at: now, version: "5.5")
        #expect(store.moments == 0)
        for _ in 0..<3 { store.recordMoment() }
        #expect(!store.isEligible(rules: rules, version: "5.5", now: now.addingTimeInterval(200 * 86_400), session: "later", calendar: utc))
        #expect(!store.isEligible(rules: rules, version: "5.6", now: now.addingTimeInterval(89 * 86_400), session: "later", calendar: utc))
        #expect(store.isEligible(rules: rules, version: "5.6", now: now.addingTimeInterval(90 * 86_400), session: "later", calendar: utc))
    }

    @Test func theReviewRequestFollowsTheSameRulesAndIsTakenOnce() {
        let suite = defaults()
        let review = HelpfulPromptStore(defaults: suite, track: .review)
        review.noteSession("install")
        for _ in 0..<3 { review.recordMoment() }
        #expect(!review.takeRequest(rules: rules, version: "5.5", now: now, session: "install", calendar: utc))
        #expect(review.moments == 3)
        #expect(review.takeRequest(rules: rules, version: "5.5", now: now, session: "later", calendar: utc))
        #expect(review.moments == 0)
        for _ in 0..<3 { review.recordMoment() }
        #expect(!review.takeRequest(rules: rules, version: "5.5", now: now.addingTimeInterval(200 * 86_400), session: "later", calendar: utc))
        #expect(!review.takeRequest(rules: rules, version: "5.6", now: now.addingTimeInterval(89 * 86_400), session: "later", calendar: utc))
        #expect(review.takeRequest(rules: rules, version: "5.6", now: now.addingTimeInterval(90 * 86_400), session: "later", calendar: utc))
    }

    @Test func theCardAndTheReviewRequestDoNotShareCounters() {
        let suite = defaults()
        let card = HelpfulPromptStore(defaults: suite)
        let review = HelpfulPromptStore(defaults: suite, track: .review)
        card.noteSession("install")
        for _ in 0..<3 { card.recordMoment(); review.recordMoment() }
        card.markShown(at: now, version: "5.5")
        #expect(card.moments == 0)
        #expect(review.moments == 3)
        #expect(review.shownVersion == nil)
        #expect(review.isEligible(rules: rules, version: "5.5", now: now, session: "later", calendar: utc))
    }

    @Test func theFirstSessionIsTheOneThePackageFirstRanIn() {
        let store = HelpfulPromptStore(defaults: defaults())
        #expect(store.isFirstSession("a"))
        #expect(store.isFirstSession("a"))
        #expect(!store.isFirstSession("b"))
    }

    @Test func rulesStayInRange() {
        let rules = SupportHelpfulPromptRules(minimumMoments: 0, cooldownDays: -5)
        #expect(rules.minimumMoments == 1)
        #expect(rules.cooldownDays == 0)
    }

    @Test @MainActor func feedbackCreatesATicketOfTheReasonsKind() async throws {
        let backend = FakeBackend()
        let model = HelpfulFeedbackModel(backend: backend)
        #expect(!model.canSend)
        model.reason = .somethingBroken
        #expect(model.canSend)
        #expect(await model.send())
        var created = try #require(await backend.created.last)
        #expect(created.kind == .problem)
        #expect(created.description == L10n.reason(.somethingBroken))
        #expect(created.context == ["source": "helpful_prompt", "reason": "something_broken"])

        model.reason = .missingFeature
        model.text = "  I’d love to see my fasts in Apple Health.\nAnd the water too. "
        #expect(await model.send())
        created = try #require(await backend.created.last)
        #expect(created.kind == .idea)
        #expect(created.title == "I’d love to see my fasts in Apple Health.")
        #expect(created.description.hasSuffix("And the water too."))

        let words = HelpfulFeedbackModel(backend: backend)
        words.text = "It drains the battery"
        #expect(await words.send())
        #expect(try #require(await backend.created.last).kind == .question)
    }

    @Test @MainActor func aFailedSendKeepsTheSheetOpen() async {
        let backend = FakeBackend()
        await backend.set(failEverything: true)
        let model = HelpfulFeedbackModel(backend: backend)
        model.reason = .tooExpensive
        #expect(!(await model.send()))
        #expect(model.failed)
    }

    @Test func eventsHaveAnalyticsNames() {
        #expect(SupportEvent.helpfulCardAnswered(.feedback).name == "support_helpful_answered")
        #expect(SupportEvent.helpfulCardAnswered(.feedback).parameters == ["answer": "feedback"])
        #expect(SupportEvent.helpfulCardAnswered(.later).parameters == ["answer": "later"])
        #expect(SupportEvent.reviewRequested.name == "support_review_requested")
        #expect(SupportEvent.helpfulFeedbackSent(reason: .tooExpensive).parameters == ["reason": "too_expensive"])
        #expect(SupportEvent.pushPermission(granted: true).parameters == ["granted": "true"])
    }
}
