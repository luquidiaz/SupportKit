import SwiftUI
import UIKit
import WebKit

/// The widget in a `WKWebView`. Navigation stays inside the support host; links to
/// anywhere else and `mailto:`/`tel:` open outside the app. File inputs use the system
/// picker (photo library, camera, files).
struct SupportWebView: UIViewRepresentable {
    let url: URL
    let environment: SupportEnvironment
    let appSlug: String?
    let model: SupportViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, environment: environment)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.applicationNameForUserAgent = [
            "SupportKit/\(SupportKit.version)", appSlug.map { "(\($0))" }
        ].compactMap { $0 }.joined(separator: " ")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.refresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: SupportViewModel
        let environment: SupportEnvironment
        weak var webView: WKWebView?

        init(model: SupportViewModel, environment: SupportEnvironment) {
            self.model = model
            self.environment = environment
        }

        @objc func refresh(_ sender: UIRefreshControl) {
            // The first page is the single-use link: reloading it would fail.
            if let webView, let current = webView.url, current.path != "/sso" {
                webView.reload()
            } else {
                sender.endRefreshing()
            }
        }

        private func finishRefreshing() {
            webView?.scrollView.refreshControl?.endRefreshing()
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            switch SupportNavigationPolicy.decide(url: navigationAction.request.url, isMainFrame: isMainFrame, environment: environment) {
            case .allow:
                return .allow
            case .cancel:
                return .cancel
            case .openExternally(let url):
                Self.openOutsideApp(url)
                return .cancel
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard navigationResponse.isForMainFrame else { return .allow }
            if let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400 {
                model.pageDidFail()
                return .cancel
            }
            if !navigationResponse.canShowMIMEType, let url = navigationResponse.response.url {
                Self.openOutsideApp(url)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finishRefreshing()
            model.pageDidFinish()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        private func handleFailure(_ error: Error) {
            finishRefreshing()
            let nsError = error as NSError
            // Our own policy cancellations are not failures.
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
            if nsError.domain == "WebKitErrorDomain", nsError.code == 102 { return }
            model.pageDidFail()
        }

        // MARK: Windows and dialogs

        /// `target="_blank"` and `window.open`: same host loads here, anything else leaves the app.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            switch SupportNavigationPolicy.decide(url: navigationAction.request.url, isMainFrame: true, environment: environment) {
            case .allow:
                webView.load(navigationAction.request)
            case .openExternally(let url):
                Self.openOutsideApp(url)
            case .cancel:
                break
            }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
            _ = await ask(message, from: webView, cancellable: false)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
            await ask(message, from: webView, cancellable: true)
        }

        private func ask(_ message: String, from webView: WKWebView, cancellable: Bool) async -> Bool {
            guard let presenter = Self.topViewController(for: webView) else { return false }
            return await withCheckedContinuation { continuation in
                let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
                if cancellable {
                    alert.addAction(UIAlertAction(title: L10n.cancel, style: .cancel) { _ in continuation.resume(returning: false) })
                }
                alert.addAction(UIAlertAction(title: L10n.ok, style: .default) { _ in continuation.resume(returning: true) })
                presenter.present(alert, animated: true)
            }
        }

        private static func openOutsideApp(_ url: URL) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }

        private static func topViewController(for webView: WKWebView) -> UIViewController? {
            var controller = webView.window?.rootViewController
            while let presented = controller?.presentedViewController {
                controller = presented
            }
            return controller
        }
    }
}
