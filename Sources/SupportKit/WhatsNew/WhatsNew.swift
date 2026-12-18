import SwiftUI

extension View {
    /// "You asked, we built it": when the app opens (or comes back) and ideas the person voted for have
    /// shipped in this version or an earlier one, a sheet shows them once. Closing it marks them as seen.
    /// It never covers another sheet or a paywall; pass `isEnabled: false` while your onboarding runs.
    public func supportWhatsNew(isEnabled: Bool = true) -> some View {
        modifier(WhatsNewModifier(isEnabled: isEnabled))
    }
}

/// Which shipped ideas to show. `launches` is the server's count of launches the person voted for
/// and hasn't seen (`/me/unread`); the list (`/roadmap`) says which ones, newest first.
enum WhatsNewPolicy {
    struct Result: Equatable {
        var ideas: [Idea]
        /// `false` when some launches wait for an update: the server's "seen" mark would hide them.
        var coversAllLaunches: Bool
    }

    static func pending(ideas: [Idea], launches: Int, appVersion: String, seen: Set<Int>) -> Result {
        guard launches > 0 else { return Result(ideas: [], coversAllLaunches: true) }
        let launched = ideas
            .filter { $0.status == .shipped && $0.voted && !seen.contains($0.id) }
            .sorted { ($0.launchedAt ?? .distantPast) > ($1.launchedAt ?? .distantPast) }
            .prefix(launches)
        let available = launched.filter { isAvailable($0, in: appVersion) }
        return Result(ideas: Array(available.prefix(3)), coversAllLaunches: available.count == launched.count)
    }

    /// Shipped in this version or earlier (or the server doesn't say which).
    static func isAvailable(_ idea: Idea, in appVersion: String) -> Bool {
        guard let version = idea.launchedVersion?.trimmingCharacters(in: .whitespaces), !version.isEmpty else { return true }
        return compare(version, appVersion) != .orderedDescending
    }

    /// Numeric, part by part: 5.10 is after 5.9; 5.6 equals 5.6.0.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let left = parts(a), right = parts(b)
        for index in 0..<max(left.count, right.count) {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
    }
}

/// Ideas already shown on this device (the server's mark is all or nothing).
struct WhatsNewStore {
    var defaults: UserDefaults = .standard
    private static let key = "SupportKit.whatsNew.seen"

    var seen: Set<Int> { Set(defaults.array(forKey: Self.key) as? [Int] ?? []) }

    func markSeen(_ ids: [Int]) {
        let all = (defaults.array(forKey: Self.key) as? [Int] ?? []) + ids
        defaults.set(Array(all.suffix(100)), forKey: Self.key)
    }
}

@MainActor
enum WhatsNewChecker {
    private static var lastCheck = Date.distantPast
    private static var isChecking = false

    /// The ideas to show now, or `nil`. At most one check every 10 minutes.
    static func check(
        backend: (any SupportBackend)? = SupportKit.backend,
        context: SupportContext = SupportKit.context,
        store: WhatsNewStore = WhatsNewStore(),
        now: Date = Date()
    ) async -> WhatsNewPolicy.Result? {
        guard !isChecking, now.timeIntervalSince(lastCheck) > 600, let backend else { return nil }
        isChecking = true
        defer { isChecking = false }
        lastCheck = now
        let unread = await SupportCenter.shared.refresh()
        guard unread.launches > 0, let ideas = try? await backend.ideas() else { return nil }
        let result = WhatsNewPolicy.pending(ideas: ideas, launches: unread.launches, appVersion: context.version, seen: store.seen)
        return result.ideas.isEmpty ? nil : result
    }

    /// The sheet closed: remember what it showed and, when it showed everything, tell the server.
    static func finish(_ result: WhatsNewPolicy.Result, backend: (any SupportBackend)? = SupportKit.backend,
                       store: WhatsNewStore = WhatsNewStore()) async {
        store.markSeen(result.ideas.map(\.id))
        guard result.coversAllLaunches, let backend else { return }
        try? await backend.markIdeasSeen()
        SupportCenter.shared.ideasSeen()
    }
}

@MainActor
enum WhatsNewPresenter {
    /// From an `idea_launched` notification: that idea's sheet, or the ideas list when it isn't in this build.
    static func open(ideaID: Int, backend: (any SupportBackend)? = SupportKit.backend, context: SupportContext = SupportKit.context) async {
        guard let backend else { return }
        guard let idea = try? await backend.ideas().first(where: { $0.id == ideaID }),
              idea.status == .shipped, WhatsNewPolicy.isAvailable(idea, in: context.version) else {
            SupportPresenter.present(SupportFlowRequest(destination: .ideas))
            return
        }
        let result = WhatsNewPolicy.Result(ideas: [idea], coversAllLaunches: false)
        SupportKit.emit(.whatsNewShown(count: 1))
        SupportPresenter.present { close in
            AnyView(WhatsNewView(ideas: result.ideas, context: context, close: close)
                .onDisappear { Task { await WhatsNewChecker.finish(result) } })
        }
    }
}

struct WhatsNewModifier: ViewModifier {
    let isEnabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var shown: Shown?

    struct Shown: Identifiable {
        let id = UUID()
        var result: WhatsNewPolicy.Result
    }

    func body(content: Content) -> some View {
        content
            .task(id: isEnabled) { await check() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await check() }
            }
            .sheet(item: $shown, onDismiss: nil) { shown in
                WhatsNewView(ideas: shown.result.ideas, context: SupportKit.context)
                    .modifier(SupportTint())
                    .onDisappear { Task { await WhatsNewChecker.finish(shown.result) } }
            }
    }

    private func check() async {
        guard isEnabled, shown == nil, SupportKit.isConfigured, !SupportCenter.shared.isShowingSupport else { return }
        guard let result = await WhatsNewChecker.check() else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard isEnabled, !SupportCenter.shared.isShowingSupport, !SupportWindows.isPresentingModal else { return }
        SupportKit.emit(.whatsNewShown(count: result.ideas.count))
        shown = Shown(result: result)
    }
}

/// The sheet: a badge, "You asked, we built it", the ideas with their votes, and Got it.
struct WhatsNewView: View {
    let ideas: [Idea]
    let context: SupportContext
    var close: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    badge
                        .padding(.top, 40)
                    VStack(spacing: 8) {
                        Text(verbatim: L10n.whatsNewTitle)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: L10n.whatsNewSubtitle(app: context.appName, version: context.version, count: ideas.count))
                            .font(.body)
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                    }
                    VStack(spacing: 10) {
                        ForEach(ideas) { idea in card(idea) }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button {
                finish()
            } label: {
                Text(verbatim: L10n.whatsNewDone)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .accessibilityIdentifier("support.whatsNew.done")
        }
        .background(Color(uiColor: .systemBackground))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { SupportCenter.shared.flowAppeared() }
        .onDisappear { SupportCenter.shared.flowDisappeared() }
    }

    private var badge: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.tint)
                .frame(width: 120, height: 120)
                .overlay {
                    Image(systemName: "lightbulb.max.fill")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.white)
                }
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 34, weight: .bold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.green)
                .background(Circle().fill(Color(uiColor: .systemBackground)).padding(-3))
                .offset(x: 14, y: -14)
        }
        .accessibilityHidden(true)
    }

    private func card(_ idea: Idea) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: idea.title)
                .font(.headline)
                .foregroundStyle(Color.primary)
            Text(verbatim: detail(idea))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            if let url = idea.releaseURL {
                Button {
                    openURL(url)
                } label: {
                    Text(verbatim: L10n.whatsNewLearnMore).font(.subheadline.weight(.semibold))
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("support.whatsNew.idea.\(idea.id)")
    }

    private func detail(_ idea: Idea) -> String {
        let voters = L10n.youAndOthers(max(0, idea.voteCount - 1))
        guard let version = idea.launchedVersion, !version.isEmpty else { return voters }
        return "\(voters) · \(L10n.shippedIn(version))"
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }
}
