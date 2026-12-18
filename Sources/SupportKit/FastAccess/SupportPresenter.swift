import SwiftUI
import UIKit

extension SupportKit {
    /// Opens a support screen over whatever is on screen, from anywhere (a deep link, a push, a
    /// quick action). Before the app has a window it waits for the scene to become active.
    @MainActor
    public static func present(_ destination: SupportDestination) {
        SupportPresenter.present(SupportFlowRequest(destination: destination))
    }
}

final class SupportHostingController: UIHostingController<AnyView> {}

@MainActor
enum SupportPresenter {
    typealias Content = (_ close: @escaping () -> Void) -> AnyView

    private static var pending: Content?
    private static var observer: NSObjectProtocol?

    static func present(_ request: SupportFlowRequest) {
        present { close in AnyView(SupportFlowView(request: request, close: close)) }
    }

    /// Any package screen as a large sheet on the top view controller (a support sheet already up is replaced).
    static func present(_ content: @escaping Content) {
        guard let top = SupportWindows.topViewController(), top.view.window != nil else {
            wait(for: content)
            return
        }
        if let current = top as? SupportHostingController {
            current.dismiss(animated: false) { show(content, over: current.presentingViewController ?? top) }
        } else {
            show(content, over: top)
        }
    }

    private static func show(_ content: Content, over presenter: UIViewController) {
        let host = SupportHostingController(rootView: AnyView(EmptyView()))
        let windowTint = presenter.view.window?.tintColor
        host.rootView = AnyView(
            content({ [weak host] in host?.dismiss(animated: true) })
                .tint(SupportKit.tint ?? windowTint.map { Color(uiColor: $0) })
        )
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [.large()]
        host.sheetPresentationController?.prefersGrabberVisible = false
        presenter.present(host, animated: true)
    }

    /// Cold launch from a quick action or a notification: no window yet. Present once the scene is active.
    private static func wait(for content: @escaping Content) {
        pending = content
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                guard let content = pending else { return }
                pending = nil
                if let observer { NotificationCenter.default.removeObserver(observer) }
                observer = nil
                present(content)
            }
        }
    }
}
