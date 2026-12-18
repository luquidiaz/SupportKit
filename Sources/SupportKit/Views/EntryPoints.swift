import SwiftUI

extension View {
    /// Presents the support hub as a large sheet.
    public func supportSheet(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            SupportFlowView(request: SupportFlowRequest(destination: .hub))
        }
    }

    /// Presents a support destination (`.hub`, `.problem`, `.idea`, `.question`, `.ideas`, `.thread(n)`)
    /// as a large sheet while `item` is not `nil`.
    public func supportSheet(item: Binding<SupportDestination?>, onDismiss: (() -> Void)? = nil) -> some View {
        modifier(SupportItemSheet(item: item, onDismiss: onDismiss))
    }
}

struct SupportItemSheet: ViewModifier {
    @Binding var item: SupportDestination?
    let onDismiss: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: onDismiss) { destination in
            SupportFlowView(request: SupportFlowRequest(destination: destination))
        }
    }
}

/// The hub inside its own navigation stack with a Done button, if you present it yourself.
public struct SupportView: View {
    public init() {}

    public var body: some View {
        SupportFlowView(request: SupportFlowRequest(destination: .hub))
    }
}

/// A button that opens the hub. Put your own label inside.
///
///     SupportButton { Label("Help", systemImage: "questionmark.bubble") }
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

/// How `SupportRow` opens the hub.
public enum SupportRowPresentation: Sendable {
    /// A large sheet. Works anywhere.
    case sheet
    /// Pushed in the `NavigationStack` the row lives in, like a Settings row (needs that stack).
    case push
}

/// The Settings row: icon, "Help & Feedback", the unread badge and a chevron. It replaces
/// "Contact support", "Suggest a feature" and "Send feedback". The badge refreshes when the row
/// appears, when support closes and when the app comes back.
public struct SupportRow: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPresented = false
    private let systemImage: String
    private let presentation: SupportRowPresentation
    private var center: SupportCenter { .shared }

    public init(systemImage: String = "questionmark.bubble", presentation: SupportRowPresentation = .sheet) {
        self.systemImage = systemImage
        self.presentation = presentation
    }

    public var body: some View {
        Group {
            switch presentation {
            case .sheet:
                Button {
                    isPresented = true
                } label: {
                    rowLabel(chevron: true)
                }
                .buttonStyle(.plain)
                .supportSheet(isPresented: $isPresented)
            case .push:
                NavigationLink {
                    SupportHubView()
                        .modifier(SupportTint())
                        .onAppear { center.flowAppeared() }
                        .onDisappear {
                            center.flowDisappeared()
                            Task { await center.refresh(force: true) }
                        }
                } label: {
                    rowLabel(chevron: false)
                }
            }
        }
        .accessibilityIdentifier("support.row")
        .task { await center.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await center.refresh() }
        }
    }

    private func rowLabel(chevron: Bool) -> some View {
        HStack(spacing: 12) {
            Label {
                Text(verbatim: L10n.hubTitle)
            } icon: {
                Image(systemName: systemImage)
            }
            Spacer(minLength: 8)
            UnreadBadge(count: center.unread.total)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

/// An icon button for any navigation bar, with the unread badge. Opens the hub.
///
///     .toolbar { ToolbarItem(placement: .topBarTrailing) { SupportToolbarButton() } }
public struct SupportToolbarButton: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPresented = false
    private let systemImage: String
    private var center: SupportCenter { .shared }

    public init(systemImage: String = "bubble.left.and.text.bubble.right") {
        self.systemImage = systemImage
    }

    public var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: systemImage)
                .overlay(alignment: .topTrailing) {
                    if center.unread.total > 0 {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
                            .offset(x: 5, y: -4)
                            .accessibilityHidden(true)
                    }
                }
        }
        .accessibilityLabel(Text(verbatim: L10n.hubTitle))
        .accessibilityValue(Text(verbatim: center.unread.total > 0 ? L10n.unread(center.unread.total) : ""))
        .accessibilityIdentifier("support.toolbar")
        .supportSheet(isPresented: $isPresented)
        .task { await center.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await center.refresh() }
        }
    }
}
