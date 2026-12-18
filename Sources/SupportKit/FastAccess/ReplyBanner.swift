import SwiftUI

extension View {
    /// When the app comes to the foreground with a new reply from the team, a small banner slides
    /// in at the top: "<Name> replied: <preview>". Tap opens the conversation; swipe up dismisses it.
    /// Each reply is announced once.
    public func supportReplyBanner(isEnabled: Bool = true) -> some View {
        modifier(ReplyBannerModifier(isEnabled: isEnabled))
    }
}

struct ReplyBannerModifier: ViewModifier {
    let isEnabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var reply: SupportCenter.Reply?
    @State private var request: SupportFlowRequest?
    @State private var drag: CGFloat = 0
    @State private var hideTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let reply {
                    ReplyBannerView(reply: reply, appName: SupportKit.context.appName)
                        .offset(y: min(0, drag))
                        .gesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { drag = $0.translation.height }
                                .onEnded { value in
                                    if value.translation.height < -24 { hide() } else { withAnimation(.spring) { drag = 0 } }
                                }
                        )
                        .onTapGesture {
                            request = SupportFlowRequest(destination: .thread(reply.number))
                            hide()
                        }
                        .accessibilityAction(named: Text(verbatim: L10n.close)) { hide() }
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .padding(.horizontal, 12)
                }
            }
            .animation(.spring(duration: 0.35), value: reply)
            .task { await check() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await check() }
            }
            .sheet(item: $request) { request in
                SupportFlowView(request: request)
            }
    }

    private func check() async {
        guard isEnabled, reply == nil, request == nil, SupportKit.isConfigured, !SupportCenter.shared.isShowingSupport else { return }
        guard let found = await SupportCenter.shared.newReply(), !SupportCenter.shared.isShowingSupport else { return }
        drag = 0
        reply = found
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            hide()
        }
    }

    private func hide() {
        hideTask?.cancel()
        reply = nil
    }
}

struct ReplyBannerView: View {
    let reply: SupportCenter.Reply
    let appName: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bubble.left.fill")
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(verbatim: L10n.replied(author: reply.author?.isEmpty == false ? reply.author! : appName, preview: reply.preview))
                .font(.subheadline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("support.banner")
    }
}
