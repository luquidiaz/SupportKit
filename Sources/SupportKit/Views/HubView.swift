import SwiftUI

/// "Help & Feedback": the three actions, your conversations, popular ideas and what shipped.
/// Push it in your own `NavigationStack`, or present it with `.supportSheet(item: .hub)`.
public struct SupportHubView: View {
    @State private var model: HubViewModel

    public init() {
        _model = State(initialValue: HubViewModel())
    }

    init(model: HubViewModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        HubContent(model: model)
    }
}

struct ThreadRoute: Hashable, Identifiable {
    var number: Int
    var id: Int { number }
}

struct HubContent: View {
    @Bindable var model: HubViewModel
    @State private var composer: TicketKind?
    @State private var openedThread: ThreadRoute?

    var body: some View {
        List {
            actions
            conversations
            if model.ideasAvailable { ideas }
            footer
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text(verbatim: L10n.hubTitle))
        .navigationBarTitleDisplayMode(.large)
        .refreshable { await model.load() }
        .task { await model.loadIfNeeded() }
        .onAppear {
            if model.state == .loaded { Task { await model.load() } }
        }
        .sheet(item: $composer) { kind in
            ComposerView(kind: kind) { number in
                composer = nil
                Task {
                    await model.load()
                    openedThread = ThreadRoute(number: number)
                }
            }
        }
        .navigationDestination(item: $openedThread) { route in
            ThreadView(number: route.number)
        }
    }

    // MARK: Sections

    private var actions: some View {
        Section {
            ForEach(TicketKind.allCases) { kind in
                Button {
                    composer = kind
                } label: {
                    ActionRow(kind: kind)
                }
                .accessibilityIdentifier("support.action.\(kind.rawValue)")
            }
        } header: {
            Text(verbatim: L10n.hubSubtitle)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .textCase(nil)
                .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private var conversations: some View {
        switch model.state {
        case .idle, .loading:
            Section {
                HStack {
                    Spacer()
                    ProgressView().accessibilityLabel(Text(verbatim: L10n.loading))
                    Spacer()
                }
            } header: {
                Text(verbatim: L10n.conversations)
            }
        case .failed:
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: L10n.conversationsError)
                        .accessibilityIdentifier("support.error")
                    Button {
                        Task { await model.load() }
                    } label: {
                        Text(verbatim: L10n.retry)
                    }
                    .accessibilityIdentifier("support.retry")
                }
                .padding(.vertical, 4)
            } header: {
                Text(verbatim: L10n.conversations)
            }
        case .loaded where model.hasConversations:
            Section {
                ForEach(model.open) { ticket in
                    conversationLink(ticket)
                }
                if !model.resolved.isEmpty {
                    Button {
                        withAnimation { model.showsResolved.toggle() }
                    } label: {
                        HStack {
                            Text(verbatim: L10n.resolved(model.resolved.count))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                                .rotationEffect(.degrees(model.showsResolved ? 90 : 0))
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityValue(Text(verbatim: model.showsResolved ? "1" : "0"))
                    .accessibilityIdentifier("support.resolved")
                    if model.showsResolved {
                        ForEach(model.resolved) { ticket in
                            conversationLink(ticket)
                        }
                    }
                }
            } header: {
                Text(verbatim: L10n.conversations)
            }
        case .loaded:
            EmptyView()
        }
    }

    private func conversationLink(_ ticket: TicketSummary) -> some View {
        NavigationLink {
            ThreadView(number: ticket.number)
                .onAppear { model.didOpen(ticket) }
        } label: {
            ConversationRow(ticket: ticket, appName: model.context.appName)
        }
        .accessibilityIdentifier("support.conversation.\(ticket.number)")
    }

    @ViewBuilder
    private var ideas: some View {
        if !model.popularIdeas.isEmpty {
            Section {
                ForEach(model.popularIdeas) { idea in
                    IdeaRow(idea: idea, subtitle: L10n.status(idea.status)) {
                        Task { await model.vote(idea) }
                    }
                }
                NavigationLink {
                    IdeasView()
                } label: {
                    Text(verbatim: L10n.seeAll).foregroundStyle(.tint)
                }
                .accessibilityIdentifier("support.ideas.all")
            } header: {
                Text(verbatim: L10n.popularIdeas)
            }
        }
        if !model.shippedIdeas.isEmpty {
            Section {
                ForEach(model.shippedIdeas) { idea in
                    ShippedRow(idea: idea)
                }
            } header: {
                Text(verbatim: L10n.whatsNew(model.context.appName))
            }
        }
    }

    private var footer: some View {
        Section {
        } footer: {
            Text(verbatim: model.context.footer)
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("support.footer")
        }
    }
}

// MARK: Rows

struct ActionRow: View {
    let kind: TicketKind

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemName: kind.systemImage, color: kind.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: L10n.title(kind))
                    .foregroundStyle(Color.primary)
                Text(verbatim: L10n.subtitle(kind))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ConversationRow: View {
    let ticket: TicketSummary
    let appName: String

    private var isUnread: Bool { ticket.unread > 0 }

    private var subtitle: String? {
        if let idea = ticket.roadmapItem {
            return [L10n.yourIdea, L10n.status(idea.status), L10n.votes(idea.voteCount)].joined(separator: " · ")
        }
        guard let preview = ticket.lastMessagePreview?.trimmingCharacters(in: .whitespacesAndNewlines), !preview.isEmpty else {
            return nil
        }
        let author = ticket.lastMessageFromReporter == true ? L10n.you : (ticket.lastMessageAuthorName ?? "")
        return author.isEmpty ? preview : L10n.preview(author: author, message: preview)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(.tint)
                .frame(width: 9, height: 9)
                .opacity(isUnread ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: ticket.title)
                        .fontWeight(isUnread ? .semibold : .regular)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let date = ticket.lastActivityAt {
                        Text(date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                }
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: isUnread ? L10n.unread(ticket.unread) : ""))
    }
}

struct IdeaRow: View {
    let idea: Idea
    let subtitle: String?
    let vote: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: idea.title)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if idea.status != .shipped {
                VoteButton(idea: idea, action: vote)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ShippedRow: View {
    let idea: Idea

    private var subtitle: String {
        var parts = [idea.launchedVersion.map(L10n.shippedIn) ?? L10n.status(.shipped)]
        if idea.voted { parts.append(L10n.youVotedForThis) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemName: "sparkles", color: .purple)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: idea.title)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
