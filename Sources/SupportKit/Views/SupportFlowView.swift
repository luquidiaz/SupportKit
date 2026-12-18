import SwiftUI
import UIKit

/// What a sheet opens: a destination, plus the screenshot that shake-to-report attaches.
struct SupportFlowRequest: Identifiable {
    let id = UUID()
    var destination: SupportDestination
    var screenshot: UIImage?
}

/// The root of every sheet the package presents. A composer opened on its own turns into the
/// new conversation after Send, so the person sees it went through.
struct SupportFlowView: View {
    let request: SupportFlowRequest
    /// Set when UIKit presents it (`SupportKit.present`); SwiftUI sheets use `dismiss`.
    var close: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var sentThread: Int?

    var body: some View {
        Group {
            if let kind = request.destination.composerKind, sentThread == nil {
                ComposerView(kind: kind, screenshot: request.screenshot, onCancel: finish) { number in
                    withAnimation { sentThread = number }
                }
            } else {
                NavigationStack {
                    root
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(action: finish) {
                                    Text(verbatim: L10n.done).fontWeight(.semibold)
                                }
                                .accessibilityIdentifier("support.done")
                            }
                        }
                }
            }
        }
        .modifier(SupportTint())
        .presentationDetents([.large])
        .onAppear { SupportCenter.shared.flowAppeared() }
        .onDisappear {
            SupportCenter.shared.flowDisappeared()
            Task { await SupportCenter.shared.refresh(force: true) }
        }
    }

    @ViewBuilder
    private var root: some View {
        if let sentThread {
            ThreadView(number: sentThread)
        } else {
            switch request.destination {
            case .thread(let number): ThreadView(number: number)
            case .ideas: IdeasView()
            default: SupportHubView()
            }
        }
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }
}

/// `SupportKit.tint` when the app set one; otherwise whatever tint the sheet inherits.
struct SupportTint: ViewModifier {
    func body(content: Content) -> some View {
        if let tint = SupportKit.tint {
            content.tint(tint)
        } else {
            content
        }
    }
}
