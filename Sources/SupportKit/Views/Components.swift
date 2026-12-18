import PhotosUI
import SwiftUI
import UIKit

/// The rounded colored square of a Settings row.
struct IconTile: View {
    let systemName: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).fill(color.gradient))
            .accessibilityHidden(true)
    }
}

extension TicketKind {
    var systemImage: String {
        switch self {
        case .problem: "exclamationmark.triangle.fill"
        case .idea: "lightbulb.fill"
        case .question: "questionmark.bubble.fill"
        }
    }

    var color: Color {
        switch self {
        case .problem: .red
        case .idea: .yellow
        case .question: .green
        }
    }
}

/// The red count of unread replies.
struct UnreadBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(verbatim: count > 99 ? "99+" : String(count))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 20)
                .background(Capsule().fill(Color.red))
                .accessibilityLabel(Text(verbatim: L10n.unread(count)))
                .accessibilityIdentifier("support.unread")
        }
    }
}

/// Up-chevron and count; filled with the tint when you voted.
struct VoteButton: View {
    let idea: Idea
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 44

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Image(systemName: "chevron.up")
                    .font(.footnote.weight(.bold))
                Text(verbatim: "\(idea.voteCount)")
                    .font(.footnote.weight(.semibold).monospacedDigit())
            }
            .frame(minWidth: width, minHeight: width)
            .foregroundStyle(idea.voted ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(idea.voted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: idea.voted)
        .accessibilityLabel(Text(verbatim: idea.voted ? L10n.voted : L10n.vote))
        .accessibilityValue(Text(verbatim: L10n.votes(idea.voteCount)))
        .accessibilityAddTraits(idea.voted ? .isSelected : [])
        .accessibilityIdentifier("support.vote.\(idea.id)")
    }
}

/// "Vote" / "Voted" capsule, inline in the composer's suggestions.
struct VoteCapsule: View {
    let idea: Idea
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(verbatim: idea.voted ? L10n.voted : L10n.vote)
            } icon: {
                Image(systemName: idea.voted ? "checkmark" : "chevron.up")
            }
            .font(.subheadline.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(idea.voted ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background(Capsule().fill(idea.voted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill))))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: idea.voted)
        .accessibilityValue(Text(verbatim: L10n.votes(idea.voteCount)))
        .accessibilityAddTraits(idea.voted ? .isSelected : [])
        .accessibilityIdentifier("support.similar.vote.\(idea.id)")
    }
}

/// Full-height error with a retry, for screens that have nothing to show yet.
struct SupportErrorState: View {
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(verbatim: L10n.errorTitle)
                    .accessibilityIdentifier("support.error")
            } icon: {
                Image(systemName: "wifi.exclamationmark")
            }
        } description: {
            Text(verbatim: L10n.errorMessage)
        } actions: {
            Button {
                Task { await retry() }
            } label: {
                Text(verbatim: L10n.retry)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("support.retry")
        }
    }
}

struct SupportLoadingState: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(Text(verbatim: L10n.loading))
            .accessibilityIdentifier("support.loading")
    }
}

// MARK: Attachments

/// Thumbnails of photos waiting to be sent, each with a remove button.
struct PendingAttachmentsStrip: View {
    let attachments: [PendingAttachment]
    let remove: (UUID) -> Void
    var size: CGFloat = 64

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(attachments) { attachment in
                    Image(uiImage: attachment.preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button {
                                remove(attachment.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)
                            .offset(x: 6, y: -6)
                            .accessibilityLabel(Text(verbatim: L10n.removeAttachment))
                            .accessibilityIdentifier("support.attachment.remove")
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(Text(verbatim: L10n.image))
                }
            }
            .padding(.vertical, 8)
            .padding(.trailing, 8)
        }
    }
}

/// The photo library and, when the device has one and the app declares `NSCameraUsageDescription`, the camera.
struct AttachmentPickers: ViewModifier {
    @Binding var showsLibrary: Bool
    @Binding var showsCamera: Bool
    let remaining: Int
    let onPick: (PendingAttachment) -> Void
    @State private var selection: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $showsLibrary, selection: $selection, maxSelectionCount: max(1, remaining),
                          matching: .images, preferredItemEncoding: .compatible)
            .onChange(of: selection) { _, items in
                guard !items.isEmpty else { return }
                selection = []
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let attachment = await PendingAttachment.make(from: data) {
                            onPick(attachment)
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { image in
                    Task {
                        if let attachment = await PendingAttachment.make(from: image) { onPick(attachment) }
                    }
                }
                .ignoresSafeArea()
            }
    }

    static var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Downloaded attachment images, kept for the session (most recent 40).
actor AttachmentImageCache {
    static let shared = AttachmentImageCache()
    private var images: [String: UIImage] = [:]
    private var order: [String] = []

    func image(ticket: Int, id: Int, backend: any SupportBackend) async throws -> UIImage {
        let key = "\(ticket)/\(id)"
        if let cached = images[key] { return cached }
        let data = try await backend.attachmentData(ticket: ticket, id: id)
        guard let image = UIImage(data: data) else { throw SupportError.invalidResponse }
        images[key] = image
        order.append(key)
        if order.count > 40 { images[order.removeFirst()] = nil }
        return image
    }
}

/// A thumbnail that loads on appear; tap opens it full screen.
struct AttachmentThumbnail: View {
    let ticket: Int
    let attachment: AttachmentInfo
    let backend: (any SupportBackend)?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var showsFull = false

    var body: some View {
        Button {
            if image != nil { showsFull = true }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if failed {
                    Image(systemName: "photo").foregroundStyle(Color.secondary)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 180, height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: L10n.image))
        .accessibilityAddTraits(.isImage)
        .task {
            guard image == nil, let backend else { return }
            do {
                image = try await AttachmentImageCache.shared.image(ticket: ticket, id: attachment.id, backend: backend)
            } catch {
                failed = true
            }
        }
        .fullScreenCover(isPresented: $showsFull) {
            if let image { FullScreenImage(image: image) }
        }
    }
}

struct FullScreenImage: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }.onEnded { _ in
                    withAnimation(.spring) { scale = 1 }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(Text(verbatim: L10n.image))
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white.opacity(0.2)))
            }
            .padding()
            .accessibilityLabel(Text(verbatim: L10n.close))
            .accessibilityIdentifier("support.image.close")
        }
        .statusBarHidden()
    }
}
