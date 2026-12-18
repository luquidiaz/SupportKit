import SwiftUI
import UIKit

/// The sheet to write a problem, an idea or a question: Cancel, title, Send.
struct ComposerView: View {
    @State private var model: ComposerViewModel
    let onSent: (Int) -> Void
    var onCancel: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var showsLibrary = false
    @State private var showsCamera = false

    enum Field { case text, email }

    init(kind: TicketKind, screenshot: UIImage? = nil, onCancel: (() -> Void)? = nil, onSent: @escaping (Int) -> Void) {
        _model = State(initialValue: ComposerViewModel(kind: kind, screenshot: screenshot))
        self.onSent = onSent
        self.onCancel = onCancel
    }

    init(model: ComposerViewModel, onCancel: (() -> Void)? = nil, onSent: @escaping (Int) -> Void) {
        _model = State(initialValue: model)
        self.onSent = onSent
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $model.text, prompt: Text(verbatim: L10n.placeholder(model.kind)), axis: .vertical) {
                        Text(verbatim: L10n.title(model.kind))
                    }
                    .lineLimit(6...14)
                    .focused($focus, equals: .text)
                    .accessibilityIdentifier("support.composer.text")
                } footer: {
                    if model.kind == .idea && model.similar.isEmpty { ideaFooter }
                }

                if model.kind == .idea, !model.similar.isEmpty {
                    Section {
                        ForEach(model.similar) { idea in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: idea.title).lineLimit(2)
                                    Text(verbatim: L10n.votes(idea.voteCount))
                                        .font(.subheadline)
                                        .foregroundStyle(Color.secondary)
                                }
                                .accessibilityElement(children: .combine)
                                Spacer(minLength: 8)
                                VoteCapsule(idea: idea) { Task { await model.vote(idea) } }
                            }
                        }
                    } header: {
                        Text(verbatim: L10n.similarHeader)
                            .accessibilityIdentifier("support.similar")
                    } footer: {
                        ideaFooter
                    }
                }

                if model.kind != .idea {
                    Section {
                        if !model.attachments.isEmpty {
                            PendingAttachmentsStrip(attachments: model.attachments, remove: model.remove)
                        }
                        if model.canAddAttachment {
                            screenshotButton
                        }
                    }

                    if model.showsEmail {
                        Section {
                            TextField(text: $model.email, prompt: Text(verbatim: L10n.emailPlaceholder)) {
                                Text(verbatim: L10n.emailLabel)
                            }
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .email)
                            .accessibilityIdentifier("support.composer.email")
                        } header: {
                            Text(verbatim: L10n.emailLabel)
                        } footer: {
                            if !model.emailIsValid {
                                Text(verbatim: L10n.emailInvalid).foregroundStyle(.red)
                            }
                        }
                    }

                    Section {
                    } footer: {
                        Text(verbatim: L10n.deviceFooter)
                    }
                }
            }
            .navigationTitle(Text(verbatim: L10n.title(model.kind)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        cancel()
                    } label: {
                        Text(verbatim: L10n.cancel)
                    }
                    .accessibilityIdentifier("support.composer.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSending {
                        ProgressView().accessibilityLabel(Text(verbatim: L10n.send))
                    } else {
                        Button {
                            Task {
                                if let number = await model.send() { onSent(number) }
                            }
                        } label: {
                            Text(verbatim: L10n.send).fontWeight(.semibold)
                        }
                        .disabled(!model.canSend)
                        .accessibilityIdentifier("support.composer.send")
                    }
                }
            }
            .alert(Text(verbatim: L10n.sendError), isPresented: $model.failed) {
                Button {} label: { Text(verbatim: L10n.ok) }
            }
            .interactiveDismissDisabled(model.hasContent || model.isSending)
            .modifier(AttachmentPickers(showsLibrary: $showsLibrary, showsCamera: $showsCamera,
                                        remaining: ComposerViewModel.maxAttachments - model.attachments.count,
                                        onPick: model.add))
            .task {
                focus = .text
                await model.loadContactEmail()
            }
            .onDisappear { model.searchTask?.cancel() }
        }
        .presentationDetents([.large])
    }

    private var ideaFooter: some View {
        Text(verbatim: L10n.ideaFooter)
    }

    @ViewBuilder
    private var screenshotButton: some View {
        let label = Label {
            Text(verbatim: L10n.addScreenshot)
        } icon: {
            Image(systemName: "photo.badge.plus")
        }
        if AttachmentPickers.cameraAvailable {
            Menu {
                Button {
                    showsLibrary = true
                } label: {
                    Label { Text(verbatim: L10n.photoLibrary) } icon: { Image(systemName: "photo.on.rectangle") }
                }
                Button {
                    showsCamera = true
                } label: {
                    Label { Text(verbatim: L10n.takePhoto) } icon: { Image(systemName: "camera") }
                }
            } label: {
                label
            }
            .accessibilityIdentifier("support.composer.screenshot")
        } else {
            Button {
                showsLibrary = true
            } label: {
                label
            }
            .accessibilityIdentifier("support.composer.screenshot")
        }
    }

    private func cancel() {
        model.searchTask?.cancel()
        if let onCancel { onCancel() } else { dismiss() }
    }
}
