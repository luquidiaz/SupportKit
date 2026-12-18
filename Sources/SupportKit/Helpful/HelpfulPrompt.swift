import Foundation
import os
import StoreKit
import SwiftUI

/// When `SupportHelpfulCard` asks "Is <App> helping you?".
public struct SupportHelpfulPromptRules: Equatable, Sendable {
    /// Success moments (`SupportKit.recordSuccessMoment()`) needed since the card last showed.
    public var minimumMoments: Int
    /// Days between two cards. The card also shows at most once per app version.
    public var cooldownDays: Int
    /// Never during the first session after install.
    public var skipsFirstSession: Bool

    public init(minimumMoments: Int = 3, cooldownDays: Int = 90, skipsFirstSession: Bool = true) {
        self.minimumMoments = max(1, minimumMoments)
        self.cooldownDays = max(0, cooldownDays)
        self.skipsFirstSession = skipsFirstSession
    }

    public static let `default` = SupportHelpfulPromptRules()
}

extension SupportKit {
    private static let helpfulRules = OSAllocatedUnfairLock(initialState: SupportHelpfulPromptRules.default)

    /// Tell the package the person just got value from the app: a fast completed, a workout logged,
    /// a document exported. After a few of these `SupportHelpfulCard` asks whether the app is helping.
    public static func recordSuccessMoment() {
        HelpfulPromptStore().recordMoment()
    }

    /// When the card shows. Defaults: after 3 moments, once per version, at most every 90 days,
    /// never in the first session.
    public static var helpfulPromptRules: SupportHelpfulPromptRules {
        get { helpfulRules.withLock { $0 } }
        set { helpfulRules.withLock { $0 = newValue } }
    }
}

/// Moments, the last card and the first session, in `UserDefaults`.
struct HelpfulPromptStore {
    var defaults: UserDefaults = .standard
    /// One per process: the session the install was first seen in.
    static let currentSession = UUID().uuidString

    private enum Key {
        static let moments = "SupportKit.helpful.moments"
        static let shownAt = "SupportKit.helpful.shownAt"
        static let shownVersion = "SupportKit.helpful.shownVersion"
        static let firstSession = "SupportKit.helpful.firstSession"
    }

    var moments: Int { defaults.integer(forKey: Key.moments) }
    var shownAt: Date? { defaults.object(forKey: Key.shownAt) as? Date }
    var shownVersion: String? { defaults.string(forKey: Key.shownVersion) }

    /// Remembers the session the package first ran in (call at configure).
    func noteSession(_ session: String = currentSession) {
        if defaults.string(forKey: Key.firstSession) == nil { defaults.set(session, forKey: Key.firstSession) }
    }

    func isFirstSession(_ session: String = currentSession) -> Bool {
        noteSession(session)
        return defaults.string(forKey: Key.firstSession) == session
    }

    func recordMoment() {
        noteSession()
        defaults.set(moments + 1, forKey: Key.moments)
    }

    func markShown(at date: Date, version: String) {
        defaults.set(date, forKey: Key.shownAt)
        defaults.set(version, forKey: Key.shownVersion)
        defaults.set(0, forKey: Key.moments)
    }

    func isEligible(rules: SupportHelpfulPromptRules, version: String, now: Date, session: String = currentSession,
                    calendar: Calendar = .current) -> Bool {
        guard moments >= rules.minimumMoments else { return false }
        if rules.skipsFirstSession, isFirstSession(session) { return false }
        if let shownVersion, shownVersion == version { return false }
        if let shownAt {
            let days = calendar.dateComponents([.day], from: shownAt, to: now).day ?? 0
            if days < rules.cooldownDays { return false }
        }
        return true
    }
}

/// "Is <App> helping you?" with "Yes, a lot", "Not really" and "Ask me later". Put it on the screen
/// of a success moment (a completed fast, a finished workout): it only takes space when the rules allow.
/// "Yes" asks StoreKit for the rating prompt; "Not really" opens "Tell us more", which sends a ticket.
/// The card never mentions ratings or stars (App Review guideline 5.6.1).
public struct SupportHelpfulCard: View {
    @Environment(\.requestReview) private var requestReview
    @State private var phase: Phase
    @State private var recordedShown = false
    @State private var showsFeedback = false

    enum Phase: Equatable { case hidden, asking, thanks, sent }

    public init() {
        _phase = State(initialValue: Self.isDue() ? .asking : .hidden)
    }

    /// Decided when the card is created (later re-creations keep the first answer).
    static func isDue(store: HelpfulPromptStore = HelpfulPromptStore(), now: Date = Date()) -> Bool {
        SupportKit.isConfigured
            && store.isEligible(rules: SupportKit.helpfulPromptRules, version: SupportKit.context.version, now: now)
    }

    /// Always shows, whatever the rules say (previews, the Example and UI tests).
    @_spi(Demo)
    public init(alwaysShows: Bool) {
        _phase = State(initialValue: alwaysShows || Self.isDue() ? .asking : .hidden)
    }

    public var body: some View {
        Group {
            switch phase {
            case .hidden: EmptyView()
            case .asking: asking.onAppear(perform: recordShown)
            case .thanks: thanks(L10n.helpfulThanks)
            case .sent: thanks(L10n.helpfulSent)
            }
        }
        .animation(.snappy, value: phase)
        .sheet(isPresented: $showsFeedback) {
            HelpfulFeedbackView { reason in
                phase = .sent
                SupportKit.emit(.helpfulFeedbackSent(reason: reason))
            }
            .modifier(SupportTint())
        }
    }

    private var appName: String { SupportKit.context.appName }

    private var asking: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(verbatim: L10n.helpfulTitle(appName))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: L10n.helpfulSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button {
                    answer(.yes)
                } label: {
                    Text(verbatim: L10n.helpfulYes).font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("support.helpful.yes")
                Button {
                    answer(.no)
                } label: {
                    Text(verbatim: L10n.helpfulNo).font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("support.helpful.no")
            }
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .controlSize(.large)
            Button {
                answer(.later)
            } label: {
                Text(verbatim: L10n.helpfulLater).font(.subheadline).foregroundStyle(Color.secondary)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("support.helpful.later")
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .modifier(SupportTint())
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    private func thanks(_ text: String) -> some View {
        Label {
            Text(verbatim: text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
        } icon: {
            Image(systemName: "heart.fill").foregroundStyle(.tint)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .modifier(SupportTint())
        .accessibilityIdentifier("support.helpful.thanks")
        .transition(.opacity)
    }

    /// Showing it counts as this version's card.
    private func recordShown() {
        guard !recordedShown else { return }
        recordedShown = true
        HelpfulPromptStore().markShown(at: Date(), version: SupportKit.context.version)
        SupportKit.emit(.helpfulCardShown)
    }

    private func answer(_ answer: SupportHelpfulAnswer) {
        SupportKit.emit(.helpfulCardAnswered(answer))
        switch answer {
        case .yes:
            phase = .thanks
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                requestReview()
                SupportKit.emit(.reviewRequested)
            }
        case .no:
            showsFeedback = true
        case .later:
            phase = .hidden
        }
    }
}

@MainActor
@Observable
final class HelpfulFeedbackModel {
    var reason: SupportFeedbackReason?
    var text = ""
    private(set) var isSending = false
    var failed = false

    @ObservationIgnored private let backend: (any SupportBackend)?

    init(backend: (any SupportBackend)? = SupportKit.backend) {
        self.backend = backend
    }

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSend: Bool { (reason != nil || !trimmedText.isEmpty) && !isSending && backend != nil }

    /// A ticket of the reason's kind (feature, bug or support). Its context says it came from the card.
    func send() async -> Bool {
        guard canSend, let backend else { return false }
        isSending = true
        failed = false
        defer { isSending = false }
        let label = reason.map(L10n.reason) ?? ""
        let description = trimmedText.isEmpty ? label : trimmedText
        var context = ["source": "helpful_prompt"]
        if let reason { context["reason"] = reason.rawValue }
        do {
            _ = try await backend.createTicket(NewTicket(
                kind: reason?.ticketKind ?? .question,
                title: trimmedText.isEmpty ? label : NewTicket.title(from: description),
                description: description,
                attachmentIDs: [],
                contactEmail: nil,
                context: context
            ))
            SupportKit.engaged()
            return true
        } catch {
            failed = true
            return false
        }
    }
}

/// "Tell us more": why it isn't helping (chips) and the person's own words.
struct HelpfulFeedbackView: View {
    @State private var model: HelpfulFeedbackModel
    let onSent: (SupportFeedbackReason?) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    init(model: HelpfulFeedbackModel = HelpfulFeedbackModel(), onSent: @escaping (SupportFeedbackReason?) -> Void) {
        _model = State(initialValue: model)
        self.onSent = onSent
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: L10n.feedbackHeading)
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: L10n.feedbackSubtitle(SupportKit.context.appName))
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                    .padding(.horizontal, 4)
                    ChipFlow(spacing: 8) {
                        ForEach(SupportFeedbackReason.allCases) { reason in chip(reason) }
                    }
                    TextField(text: $model.text, prompt: Text(verbatim: L10n.feedbackPlaceholder), axis: .vertical) {
                        Text(verbatim: L10n.feedbackPlaceholder)
                    }
                    .lineLimit(6...12)
                    .focused($focused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("support.feedback.text")
                    Label {
                        Text(verbatim: SupportPushCenter.shared.isEnabled ? L10n.feedbackNotePush : L10n.feedbackNote)
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    } icon: {
                        Image(systemName: "bubble.left").foregroundStyle(Color.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(Text(verbatim: L10n.feedbackTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: L10n.cancel) }
                        .accessibilityIdentifier("support.feedback.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSending {
                        ProgressView().accessibilityLabel(Text(verbatim: L10n.send))
                    } else {
                        Button {
                            Task {
                                if await model.send() {
                                    onSent(model.reason)
                                    dismiss()
                                }
                            }
                        } label: {
                            Text(verbatim: L10n.send).fontWeight(.semibold)
                        }
                        .disabled(!model.canSend)
                        .accessibilityIdentifier("support.feedback.send")
                    }
                }
            }
            .alert(Text(verbatim: L10n.sendError), isPresented: $model.failed) {
                Button {} label: { Text(verbatim: L10n.ok) }
            }
            .interactiveDismissDisabled(!model.trimmedText.isEmpty || model.isSending)
        }
        .presentationDetents([.large])
        .onAppear { SupportCenter.shared.flowAppeared() }
        .onDisappear { SupportCenter.shared.flowDisappeared() }
    }

    private func chip(_ reason: SupportFeedbackReason) -> some View {
        let selected = model.reason == reason
        return Button {
            model.reason = selected ? nil : reason
        } label: {
            Text(verbatim: L10n.reason(reason))
                .font(.subheadline)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background {
                    Capsule().fill(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)))
                }
                .overlay {
                    Capsule().strokeBorder(selected ? Color.clear : Color(uiColor: .separator), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("support.feedback.reason.\(reason.rawValue)")
    }
}

/// Lays chips out left to right, wrapping to new lines.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
