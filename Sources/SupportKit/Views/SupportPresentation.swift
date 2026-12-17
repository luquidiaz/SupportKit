import SwiftUI

extension View {
    /// Presents support full screen. A fresh single-use link is requested every time it opens.
    public func supportSheet(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil) -> some View {
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            SupportView()
        }
    }
}

/// A button that opens support. Put your own label inside.
///
///     SupportButton { Label("Contact us", systemImage: "questionmark.bubble") }
public struct SupportButton<Label: View>: View {
    @State private var isPresented = false
    private let label: Label

    public init(@ViewBuilder label: () -> Label) {
        self.label = label()
    }

    public var body: some View {
        Button {
            isPresented = true
        } label: {
            label
        }
        .supportSheet(isPresented: $isPresented)
    }
}

/// A ready-made Settings row: icon, "Help & Support", the unread count and a chevron.
/// Refreshes the count when it appears, when support closes and when the app comes back.
public struct SupportRow: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPresented = false
    @State private var unread = 0
    private let systemImage: String

    public init(systemImage: String = "questionmark.bubble") {
        self.systemImage = systemImage
    }

    public var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 12) {
                Label(L10n.title, systemImage: systemImage)
                Spacer(minLength: 8)
                if unread > 0 {
                    Text(verbatim: unread > 99 ? "99+" : String(unread))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                        .accessibilityIdentifier("support.unread")
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("support.row")
        .supportSheet(isPresented: $isPresented)
        .task(id: isPresented) {
            guard !isPresented else { return }
            unread = await SupportKit.unreadCount()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !isPresented else { return }
            Task { unread = await SupportKit.unreadCount() }
        }
    }
}
