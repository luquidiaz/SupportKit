import UIKit

/// Home Screen quick actions (long press on the app icon).
public enum SupportQuickAction: String, CaseIterable, Sendable {
    /// "Send feedback": opens the composer for a problem.
    case sendFeedback = "supportkit.feedback"
    /// "Suggest a feature": opens the idea composer.
    case suggestFeature = "supportkit.idea"

    public var destination: SupportDestination {
        switch self {
        case .sendFeedback: .problem
        case .suggestFeature: .idea
        }
    }

    @MainActor
    public var shortcutItem: UIApplicationShortcutItem {
        switch self {
        case .sendFeedback:
            UIApplicationShortcutItem(type: rawValue, localizedTitle: L10n.sendFeedback, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "exclamationmark.bubble"))
        case .suggestFeature:
            UIApplicationShortcutItem(type: rawValue, localizedTitle: L10n.title(.idea), localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "lightbulb"))
        }
    }
}

extension SupportKit {
    /// Adds the package's quick actions to `UIApplication.shared.shortcutItems`, keeping the app's own
    /// (call it at launch; titles follow the current language).
    @MainActor
    public static func registerQuickActions(_ actions: [SupportQuickAction] = SupportQuickAction.allCases) {
        let own = (UIApplication.shared.shortcutItems ?? []).filter { SupportQuickAction(rawValue: $0.type) == nil }
        UIApplication.shared.shortcutItems = own + actions.map(\.shortcutItem)
    }

    /// Route a quick action here from the scene delegate. Returns `false` when it isn't one of ours.
    @MainActor
    @discardableResult
    public static func handle(shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard let action = SupportQuickAction(rawValue: shortcutItem.type) else { return false }
        present(action.destination)
        return true
    }
}
