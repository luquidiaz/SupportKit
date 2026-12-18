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
    private static var pending: SupportFlowRequest?
    private static var observer: NSObjectProtocol?

    static func present(_ request: SupportFlowRequest) {
        guard let top = SupportWindows.topViewController(), top.view.window != nil else {
            wait(for: request)
            return
        }
        if let current = top as? SupportHostingController {
            current.dismiss(animated: false) { show(request, over: current.presentingViewController ?? top) }
        } else {
            show(request, over: top)
        }
    }

    private static func show(_ request: SupportFlowRequest, over presenter: UIViewController) {
        let host = SupportHostingController(rootView: AnyView(EmptyView()))
        let windowTint = presenter.view.window?.tintColor
        host.rootView = AnyView(
            SupportFlowView(request: request, close: { [weak host] in host?.dismiss(animated: true) })
                .tint(SupportKit.tint ?? windowTint.map { Color(uiColor: $0) })
        )
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [.large()]
        host.sheetPresentationController?.prefersGrabberVisible = false
        presenter.present(host, animated: true)
    }

    /// Cold launch from a quick action: no window yet. Present once the scene is active.
    private static func wait(for request: SupportFlowRequest) {
        pending = request
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                guard let request = pending else { return }
                pending = nil
                if let observer { NotificationCenter.default.removeObserver(observer) }
                observer = nil
                present(request)
            }
        }
    }
}
