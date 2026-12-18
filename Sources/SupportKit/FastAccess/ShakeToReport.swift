import SwiftUI
import UIKit

extension Notification.Name {
    static let supportKitDeviceDidShake = Notification.Name("SupportKit.deviceDidShake")
}

extension UIWindow {
    /// Shake reaches the window when nothing in the responder chain handles it. It only posts a
    /// notification: nothing happens unless a view uses `.supportShakeToReport()`.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .supportKitDeviceDidShake, object: self)
        }
    }
}

extension View {
    /// Shaking the device opens "Report a problem" with a screenshot of the current screen
    /// already attached (the person can remove it). Opt in once, near the root of the app.
    public func supportShakeToReport(isEnabled: Bool = true) -> some View {
        modifier(ShakeToReportModifier(isEnabled: isEnabled))
    }
}

struct ShakeToReportModifier: ViewModifier {
    let isEnabled: Bool
    @State private var request: SupportFlowRequest?
    @State private var lastShake = Date.distantPast

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .supportKitDeviceDidShake)) { _ in
                guard isEnabled, request == nil, !SupportCenter.shared.isShowingSupport,
                      Date().timeIntervalSince(lastShake) > 1.5,
                      UIApplication.shared.applicationState == .active else { return }
                lastShake = Date()
                request = SupportFlowRequest(destination: .problem, screenshot: ImageProcessing.screenshot())
            }
            .sheet(item: $request) { request in
                SupportFlowView(request: request)
            }
    }
}
