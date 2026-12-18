import Foundation
import Testing
import UIKit
@testable import SupportKit

private let dark = Idea.make(2, "Dark mode for the widget", status: .planned, votes: 41)

@Suite("Composer")
@MainActor
struct ComposerTests {

    @Test func typingFastAsksForSimilarIdeasOnce() async {
        let backend = FakeBackend()
        await backend.set(similar: [dark])
        let composer = ComposerViewModel(kind: .idea, backend: backend, showsEmail: true, debounce: .milliseconds(80))
        for text in ["d", "da", "dar", "dark", "dark m", "dark mode"] { composer.text = text }
        await composer.searchTask?.value

        #expect(await backend.similarQueries == ["dark mode"])
        #expect(composer.similar == [dark])
        #expect(!composer.showsEmail)
    }

    @Test func fewerThanThreeCharactersDontAsk() async {
        let backend = FakeBackend()
        await backend.set(similar: [dark])
        let composer = ComposerViewModel(kind: .idea, backend: backend, showsEmail: true, debounce: .milliseconds(10))
        composer.text = "dark"
        composer.text = "da"
        #expect(composer.searchTask == nil)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(await backend.similarQueries.isEmpty)
        #expect(composer.similar.isEmpty)
    }

    @Test func problemsNeverSearchIdeas() async {
        let backend = FakeBackend()
        let composer = ComposerViewModel(kind: .problem, backend: backend, showsEmail: true, debounce: .milliseconds(1))
        composer.text = "The timer stopped"
        #expect(composer.searchTask == nil)
        #expect(composer.showsEmail)
    }

    @Test func aFailedVoteGoesBack() async {
        let backend = FakeBackend()
        await backend.set(similar: [dark])
        await backend.set(failVotes: true)
        let composer = ComposerViewModel(kind: .idea, backend: backend, showsEmail: false, debounce: .milliseconds(1))
        composer.text = "dark"
        await composer.searchTask?.value
        await composer.vote(dark)
        #expect(composer.similar == [dark])
    }

    @Test func sendingUploadsThenCreatesWithATitle() async throws {
        let backend = FakeBackend()
        let screenshot = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 80)).image { _ in }
        let composer = ComposerViewModel(kind: .problem, backend: backend, showsEmail: true, screenshot: screenshot)
        #expect(composer.attachments.count == 1)
        composer.text = "  The timer stopped overnight\nIt was at 14 h  "
        composer.email = "bad@"
        #expect(!composer.canSend)
        composer.email = "me@example.com"

        let number = await composer.send()

        #expect(number == 77)
        let created = try #require(await backend.created.first)
        #expect(created.kind == .problem)
        #expect(created.title == "The timer stopped overnight")
        #expect(created.description == "The timer stopped overnight\nIt was at 14 h")
        #expect(created.attachmentIDs == [301])
        #expect(created.contactEmail == "me@example.com")
        #expect(await backend.uploads.first?.1 == nil)
    }

    @Test func theSavedEmailIsOffered() async {
        let composer = ComposerViewModel(kind: .question, backend: FakeBackend(), showsEmail: true)
        await composer.loadContactEmail()
        #expect(composer.email == "saved@example.com")
    }

    @Test func aFailureKeepsTheDraft() async {
        let backend = FakeBackend()
        await backend.set(failEverything: true)
        let composer = ComposerViewModel(kind: .question, backend: backend, showsEmail: false)
        composer.text = "How do I restore Premium?"
        #expect(await composer.send() == nil)
        #expect(composer.failed)
        #expect(composer.text == "How do I restore Premium?")
    }
}

@Suite("Votes")
@MainActor
struct VotingTests {

    @Test func aVoteMovesAtOnceThenTakesTheServerCount() async {
        let backend = FakeBackend()
        await backend.set(ideas: [dark])
        var seen: [Idea] = []
        let ok = await Voting.toggle(dark, backend: backend) { seen.append($0) }
        #expect(ok)
        #expect(seen.map(\.voteCount) == [42, 51])
        #expect(seen.map(\.voted) == [true, true])
    }

    @Test func aRejectedVoteRollsBack() async {
        let backend = FakeBackend()
        await backend.set(failVotes: true)
        let ideas = IdeasViewModel(backend: backend)
        await backend.set(ideas: [dark])
        await ideas.load()
        await ideas.vote(dark)
        #expect(ideas.ideas == [dark])
        #expect(await backend.calls.contains("vote.2.true"))
    }

    @Test func unvotingNeverGoesBelowZero() {
        let idea = Idea.make(1, "x", votes: 0, voted: true)
        #expect(Voting.toggled(idea).voteCount == 0)
        #expect(!Voting.toggled(idea).voted)
    }
}

@Suite("Hub and ideas")
@MainActor
struct HubTests {
    private let day: TimeInterval = 86_400

    @Test func conversationsAndIdeasAreGrouped() async {
        let backend = FakeBackend()
        let now = Date()
        await backend.set(
            open: [.make(1, at: now.addingTimeInterval(-3 * day)), .make(2, unread: 1, at: now)],
            closed: [.make(3, status: "closed", stage: "resolved", at: now.addingTimeInterval(-day))]
        )
        await backend.set(ideas: [
            .make(1, "Health", status: .inProgress, votes: 128),
            dark,
            .make(3, "Plans", status: .underReview, votes: 23),
            .make(5, "Tiny", status: .underReview, votes: 1),
            .make(4, "Reminders", status: .shipped, votes: 87, voted: true, launchedAt: now.addingTimeInterval(-day)),
            .make(6, "Older", status: .shipped, votes: 300, launchedAt: now.addingTimeInterval(-9 * day))
        ])
        let hub = HubViewModel(backend: backend, context: .fixture)
        await hub.load()

        #expect(hub.state == .loaded)
        #expect(hub.open.map(\.number) == [2, 1])
        #expect(hub.resolved.map(\.number) == [3])
        #expect(hub.popularIdeas.map(\.id) == [1, 2, 3])
        #expect(hub.shippedIdeas.map(\.id) == [4, 6])
        #expect(await backend.seenCalls == 1)

        await hub.load()
        #expect(await backend.seenCalls == 1)
    }

    @Test func withoutLaunchesTheHubDoesntMarkThemSeen() async {
        let backend = FakeBackend()
        await backend.set(ideas: [dark])
        let hub = HubViewModel(backend: backend, context: .fixture)
        await hub.load()
        #expect(await backend.seenCalls == 0)
    }

    @Test func ideasThatTheSessionCantReadHideTheirSections() async {
        let backend = FakeBackend()
        await backend.set(ideasError: .http(status: 403))
        let hub = HubViewModel(backend: backend, context: .fixture)
        await hub.load()
        #expect(hub.state == .loaded)
        #expect(!hub.ideasAvailable)
    }

    @Test func offlineShowsTheErrorState() async {
        let backend = FakeBackend()
        await backend.set(failEverything: true)
        let hub = HubViewModel(backend: backend, context: .fixture)
        await hub.load()
        #expect(hub.state == .failed)
        #expect(hub.ideasAvailable)
    }

    @Test func ideasAreSectionedSearchedAndMarkedSeenOnce() async {
        let backend = FakeBackend()
        await backend.set(ideas: [
            .make(4, "Reminders", status: .shipped, launchedAt: Date()),
            .make(3, "Custom plans", status: .underReview, votes: 23),
            dark,
            .make(1, "Apple Health", status: .inProgress, votes: 128)
        ])
        let ideas = IdeasViewModel(backend: backend)
        await ideas.load()
        await ideas.load()

        #expect(ideas.sections.map(\.status) == [.inProgress, .planned, .underReview, .shipped])
        ideas.query = "WIDGET"
        #expect(ideas.sections.map(\.status) == [.planned])
        #expect(await backend.seenCalls == 1)
    }
}

@Suite("Thread")
@MainActor
struct ThreadTests {

    private func detail(status: String = "open", stage: String = "waiting_response", agentLast: Bool = true) -> TicketDetail {
        let agent = SupportPerson(id: 2, name: "Sofi", isAgent: true)
        let me = SupportPerson(id: 1, name: "Anónimo", isAgent: false)
        return TicketDetail(
            number: 12, title: "Timer", description: "It stopped", type: "bug", status: status, stage: stage,
            createdAt: Date(), reporter: me,
            attachments: [AttachmentInfo(id: 5, filename: "a.jpg", mimetype: "image/jpeg", size: 1)],
            comments: [SupportComment(id: 1, author: agentLast ? agent : me, content: "Try again?", attachments: [], createdAt: Date())],
            csatEligible: stage == "resolved", hasCSAT: false, canReopen: true, roadmapItem: nil)
    }

    @Test func messagesStartWithTheReportAndLabelTheTeam() async {
        let backend = FakeBackend()
        await backend.set(detail: detail())
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()

        #expect(thread.messages.map(\.isMine) == [true, false])
        #expect(thread.messages[0].attachments.map(\.id) == [5])
        #expect(thread.messages[1].authorName == "Sofi")
        #expect(await backend.calls.contains("read.12"))
        #expect(thread.showsCSAT)
    }

    @Test func noQuestionWhenThePersonSpokeLast() async {
        let backend = FakeBackend()
        await backend.set(detail: detail(agentLast: false))
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()
        #expect(!thread.showsCSAT)
    }

    @Test func yesClosesThenRates() async {
        let backend = FakeBackend()
        await backend.set(detail: detail())
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()
        await thread.answerCSAT(solved: true)

        let calls = await backend.calls
        let close = calls.firstIndex(of: "close.12")
        let csat = calls.firstIndex(of: "csat.12.3")
        #expect(close != nil && csat != nil && close! < csat!)
        #expect(thread.csatState == .thanked)
        #expect(!thread.showsCSAT)
    }

    @Test func yesOnAResolvedTicketOnlyRates() async {
        let backend = FakeBackend()
        await backend.set(detail: detail(status: "closed", stage: "resolved"))
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()
        await thread.answerCSAT(solved: true)
        let calls = await backend.calls
        #expect(!calls.contains("close.12"))
        #expect(calls.contains("csat.12.3"))
    }

    @Test func notYetFocusesTheComposer() async {
        let backend = FakeBackend()
        await backend.set(detail: detail())
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()
        await thread.answerCSAT(solved: false)
        #expect(thread.focusRequest == 1)
        #expect(!thread.showsCSAT)
        #expect(await !backend.calls.contains { $0.hasPrefix("csat") })
    }

    @Test func writingInAClosedThreadReopensFirst() async {
        let backend = FakeBackend()
        await backend.set(detail: detail(status: "closed", stage: "resolved"))
        let thread = ThreadViewModel(number: 12, backend: backend, context: .fixture)
        await thread.load()
        thread.draft = "  It happened again "
        await thread.send()

        let calls = await backend.calls
        let reopen = calls.firstIndex(of: "reopen.12")
        let comment = calls.firstIndex(of: "comment.12:It happened again:[]")
        #expect(reopen != nil && comment != nil && reopen! < comment!)
        #expect(thread.draft.isEmpty)
        #expect(thread.messages.count == 3)
    }
}

@Suite("Unread badge")
@MainActor
struct UnreadTests {

    private func center(_ backend: FakeBackend?, provider: (@Sendable () async throws -> Int)? = nil,
                        clock: Clock = Clock()) -> SupportCenter {
        let defaults = UserDefaults(suiteName: "SupportKitTests.\(UUID().uuidString)")!
        return SupportCenter(backend: { backend }, unreadProvider: { provider }, defaults: defaults, now: { clock.now })
    }

    final class Clock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_000_000)
    }

    @Test func theBadgeTracksRepliesAndLaunches() async {
        let backend = FakeBackend()
        await backend.set(unread: SupportUnread(total: 3, replies: 2, launches: 1))
        let center = center(backend)
        #expect(await center.refresh() == SupportUnread(total: 3, replies: 2, launches: 1))

        center.markRead(.make(7, unread: 2))
        #expect(center.unread == SupportUnread(total: 1, replies: 0, launches: 1))
        center.ideasSeen()
        #expect(center.unread == .zero)
    }

    @Test func refreshesAreThrottledAndShared() async {
        let backend = FakeBackend()
        let clock = Clock()
        let center = center(backend, clock: clock)
        async let a = center.refresh()
        async let b = center.refresh()
        _ = await (a, b)
        _ = await center.refresh()
        #expect(await backend.unreadCalls == 1)

        clock.now += 6
        _ = await center.refresh()
        _ = await center.refresh(force: true)
        #expect(await backend.unreadCalls == 3)
    }

    @Test func errorsKeepTheLastValue() async {
        let backend = FakeBackend()
        await backend.set(unread: SupportUnread(total: 2, replies: 2, launches: 0))
        let center = center(backend)
        _ = await center.refresh(force: true)
        await backend.set(failEverything: true)
        #expect(await center.refresh(force: true).total == 2)
    }

    @Test func theAppsOwnCountWins() async {
        let center = center(FakeBackend(), provider: { 4 })
        #expect(await center.refresh(force: true) == SupportUnread(total: 4, replies: 4, launches: 0))
    }

    @Test func notConfiguredIsZero() async {
        #expect(await center(nil).refresh(force: true) == .zero)
    }

    @Test func eachReplyIsAnnouncedOnce() async {
        let backend = FakeBackend()
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        await backend.set(unread: SupportUnread(total: 1, replies: 1, launches: 0))
        await backend.set(open: [.make(9, unread: 1, at: at), .make(8, unread: 1, at: at, fromReporter: true)])
        let center = center(backend)

        let reply = await center.newReply()
        #expect(reply?.number == 9)
        #expect(reply?.author == "Sofi")
        #expect(reply?.preview == "Reply 9")
        #expect(await center.newReply() == nil)
    }
}
