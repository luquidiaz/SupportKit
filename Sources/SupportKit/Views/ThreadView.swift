import SwiftUI

/// One conversation, like Messages: your bubbles on the right in the tint, the team's on the left.
struct ThreadView: View {
    @State private var model: ThreadViewModel
    @FocusState private var composerFocused: Bool
    @State private var showsLibrary = false
    @State private var showsCamera = false
    private let backend = SupportKit.backend

    init(number: Int) {
        _model = State(initialValue: ThreadViewModel(number: number))
    }

    init(model: ThreadViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(Text(verbatim: model.title))
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            .onChange(of: model.focusRequest) { _, _ in composerFocused = true }
            .alert(Text(verbatim: L10n.sendError), isPresented: $model.failed) {
                Button {} label: { Text(verbatim: L10n.ok) }
            }
            .modifier(AttachmentPickers(showsLibrary: $showsLibrary, showsCamera: $showsCamera,
                                        remaining: ComposerViewModel.maxAttachments - model.pending.count,
                                        onPick: model.add))
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            SupportLoadingState()
        case .failed:
            SupportErrorState { await model.load() }
        case .loaded:
            conversation
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? model.messages[index - 1] : nil
                        if let date = message.date, previous?.date.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) ?? true {
                            DaySeparator(date: date)
                        }
                        MessageBubble(
                            message: message,
                            showsAuthor: !message.isMine && (previous?.isMine ?? true || previous?.authorName != message.authorName),
                            appName: model.context.appName,
                            ticket: model.number,
                            backend: backend
                        )
                        .id(message.id)
                    }
                    if model.showsCSAT {
                        CSATCard(isBusy: model.csatState == .answering) { solved in
                            Task { await model.answerCSAT(solved: solved) }
                        }
                        .padding(.top, 8)
                        .id("csat")
                    } else if model.csatState == .thanked {
                        Text(verbatim: L10n.csatThanks)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                            .padding(.top, 8)
                            .accessibilityIdentifier("support.csat.thanks")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await model.load() }
            .onChange(of: model.messages.count) { _, _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if model.canWrite {
            VStack(spacing: 0) {
                if !model.pending.isEmpty {
                    PendingAttachmentsStrip(attachments: model.pending, remove: model.remove, size: 56)
                        .padding(.horizontal, 12)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    photoButton
                    TextField(text: $model.draft, prompt: Text(verbatim: L10n.messagePlaceholder), axis: .vertical) {
                        Text(verbatim: L10n.messagePlaceholder)
                    }
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color(.separator)))
                    .accessibilityIdentifier("support.thread.text")
                    sendButton
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.bar)
        } else if model.detail != nil {
            Text(verbatim: L10n.threadClosed)
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(.bar)
        }
    }

    @ViewBuilder
    private var photoButton: some View {
        let icon = Image(systemName: "plus")
            .font(.body.weight(.semibold))
            .frame(width: 36, height: 36)
            .background(Circle().fill(Color(.tertiarySystemFill)))
        if AttachmentPickers.cameraAvailable {
            Menu {
                Button { showsLibrary = true } label: {
                    Label { Text(verbatim: L10n.photoLibrary) } icon: { Image(systemName: "photo.on.rectangle") }
                }
                Button { showsCamera = true } label: {
                    Label { Text(verbatim: L10n.takePhoto) } icon: { Image(systemName: "camera") }
                }
            } label: { icon }
            .accessibilityLabel(Text(verbatim: L10n.addPhoto))
            .accessibilityIdentifier("support.thread.photo")
        } else {
            Button { showsLibrary = true } label: { icon }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: L10n.addPhoto))
                .accessibilityIdentifier("support.thread.photo")
        }
    }

    private var sendButton: some View {
        Button {
            Task { await model.send() }
        } label: {
            Group {
                if model.isSending {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, model.canSend ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.systemGray3)))
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .disabled(!model.canSend)
        .accessibilityLabel(Text(verbatim: L10n.send))
        .accessibilityIdentifier("support.thread.send")
    }
}

struct DaySeparator: View {
    let date: Date

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return L10n.today }
        if calendar.isDateInYesterday(date) { return L10n.yesterday }
        let sameYear = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
        return sameYear
            ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    var body: some View {
        Text(verbatim: label)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.secondary)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }
}

struct MessageBubble: View {
    let message: ThreadMessage
    let showsAuthor: Bool
    let appName: String
    let ticket: Int
    let backend: (any SupportBackend)?

    private var images: [AttachmentInfo] { message.attachments.filter(\.isImage) }
    private var files: [AttachmentInfo] { message.attachments.filter { !$0.isImage } }

    var body: some View {
        HStack(alignment: .bottom) {
            if message.isMine { Spacer(minLength: 48) }
            VStack(alignment: message.isMine ? .trailing : .leading, spacing: 4) {
                if showsAuthor {
                    Text(verbatim: L10n.teamLabel(name: message.authorName, app: appName))
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 12)
                }
                ForEach(images) { image in
                    AttachmentThumbnail(ticket: ticket, attachment: image, backend: backend)
                }
                ForEach(files) { file in
                    Label { Text(verbatim: file.filename).lineLimit(1) } icon: { Image(systemName: "doc") }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(bubbleShape.fill(Color(.secondarySystemBackground)))
                }
                if !message.text.isEmpty {
                    Text(verbatim: message.text)
                        .foregroundStyle(message.isMine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(bubbleShape.fill(message.isMine ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemBackground))))
                        .textSelection(.enabled)
                }
            }
            if !message.isMine { Spacer(minLength: 48) }
        }
        .modifier(BubbleAccessibility(combined: images.isEmpty, label: accessibilityText,
                                      identifier: message.isMine ? "support.bubble.mine" : "support.bubble.team"))
    }

    private var bubbleShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    private var accessibilityText: String {
        let who = message.isMine ? L10n.you : L10n.teamLabel(name: message.authorName, app: appName)
        var parts = [who, message.text]
        if !images.isEmpty { parts.append(images.count == 1 ? L10n.image : "\(images.count) × \(L10n.image)") }
        if let date = message.date { parts.append(date.formatted(date: .omitted, time: .shortened)) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct CSATCard: View {
    let isBusy: Bool
    let answer: (Bool) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: L10n.csatQuestion)
                .font(.headline)
                .accessibilityIdentifier("support.csat")
            HStack(spacing: 10) {
                Button {
                    answer(true)
                } label: {
                    Text(verbatim: L10n.csatYes).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("support.csat.yes")
                Button {
                    answer(false)
                } label: {
                    Text(verbatim: L10n.csatNo).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("support.csat.no")
            }
            .controlSize(.large)
            .disabled(isBusy)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemBackground)))
    }
}

/// A text bubble reads as one element. A bubble with photos keeps them reachable (each opens full screen).
struct BubbleAccessibility: ViewModifier {
    let combined: Bool
    let label: String
    let identifier: String

    func body(content: Content) -> some View {
        if combined {
            content
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
