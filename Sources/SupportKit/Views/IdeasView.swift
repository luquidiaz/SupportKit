import SwiftUI

/// Every idea by status, searchable, with votes. Opening it marks shipped ideas as seen.
struct IdeasView: View {
    @State private var model: IdeasViewModel
    @State private var composing = false
    @State private var sentThread: ThreadRoute?

    init() {
        _model = State(initialValue: IdeasViewModel())
    }

    init(model: IdeasViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(Text(verbatim: L10n.ideasTitle))
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $model.query, prompt: Text(verbatim: L10n.ideasSearch))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        composing = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text(verbatim: L10n.title(.idea)))
                    .accessibilityIdentifier("support.ideas.add")
                }
            }
            .task { await model.load() }
            .refreshable { await model.load() }
            .sheet(isPresented: $composing) {
                ComposerView(kind: .idea) { number in
                    composing = false
                    sentThread = ThreadRoute(number: number)
                }
            }
            .navigationDestination(item: $sentThread) { route in
                ThreadView(number: route.number)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            SupportLoadingState()
        case .failed:
            SupportErrorState { await model.load() }
        case .loaded:
            let sections = model.sections
            if sections.isEmpty {
                if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView {
                        Label { Text(verbatim: L10n.ideasTitle) } icon: { Image(systemName: "lightbulb") }
                    } description: {
                        Text(verbatim: L10n.ideasEmpty)
                    }
                } else {
                    ContentUnavailableView.search(text: model.query)
                }
            } else {
                List {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.ideas) { idea in
                                IdeaRow(idea: idea, subtitle: subtitle(idea)) {
                                    Task { await model.vote(idea) }
                                }
                            }
                        } header: {
                            Text(verbatim: L10n.status(section.status))
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .accessibilityIdentifier("support.ideas.list")
            }
        }
    }

    private func subtitle(_ idea: Idea) -> String? {
        var parts: [String] = []
        if idea.status == .shipped, let version = idea.launchedVersion { parts.append(L10n.shippedIn(version)) }
        if idea.mine {
            parts.append(L10n.yourIdea)
        } else if idea.voted {
            parts.append(idea.status == .shipped ? L10n.youVotedForThis : L10n.youVoted)
        }
        if idea.status == .shipped, parts.isEmpty { parts.append(L10n.votes(idea.voteCount)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
