import Foundation
import Testing
@testable import SupportKit

@MainActor
@Suite("Support screen state")
struct ViewModelTests {
    private let link = URL(string: "https://soporte.fichai.com/sso?app=a&token=spl_1")!

    @Test func startsLoadingThenShowsThePageOnceItFinishes() async {
        let link = link
        let model = SupportViewModel(fetchURL: { link })
        #expect(model.phase == .loading)
        await model.start()
        #expect(model.url == link)
        #expect(model.phase == .loading)
        model.pageDidFinish()
        #expect(model.phase == .ready)
    }

    @Test func aFailedRequestShowsTheErrorAndRetryAsksForAnotherLink() async {
        let calls = Counter()
        let model = SupportViewModel(fetchURL: {
            let n = calls.next()
            if n == 1 { throw SupportError.transport(.timedOut) }
            return URL(string: "https://soporte.fichai.com/sso?app=a&token=spl_\(n)")!
        })
        await model.start()
        #expect(model.phase == .failed)
        #expect(model.url == nil)

        await model.retry()
        #expect(model.phase == .loading)
        #expect(model.url?.absoluteString.hasSuffix("spl_2") == true)
    }

    @Test func aPageFailureDropsTheSingleUseLink() async {
        let link = link
        let model = SupportViewModel(fetchURL: { link })
        await model.start()
        model.pageDidFail()
        #expect(model.phase == .failed)
        #expect(model.url == nil)
    }

    @Test func startIsIdempotentWhileALinkIsLoaded() async {
        let calls = Counter()
        let model = SupportViewModel(fetchURL: {
            _ = calls.next()
            return URL(string: "https://soporte.fichai.com/sso?token=a")!
        })
        await model.start()
        await model.start()
        #expect(calls.value == 1)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func next() -> Int { lock.withLock { count += 1; return count } }
}
