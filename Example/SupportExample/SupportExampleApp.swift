@_spi(Demo) import SupportKit
import SwiftUI
import UIKit

/// Host app to try the package by hand and to run its UI tests.
///
/// It starts on an in-memory demo service (no network). No real key lives here; pick a mode with
/// environment variables (Scheme → Run → Arguments):
/// - `SUPPORT_EXAMPLE_PUBLIC_KEY=spp_…` anonymous mode against the real API.
/// - `SUPPORT_EXAMPLE_FAIL=1` the demo, offline: every call fails.
/// - `SUPPORT_EXAMPLE_BANNER=0` no reply banner (the UI tests use it so it never covers a button).
/// - `SUPPORT_EXAMPLE_OPEN=hub|problem|idea|question|ideas|<number>` opens that screen at launch.
/// - `SUPPORT_EXAMPLE_WHATSNEW=1` shows "You asked, we built it" for the demo's shipped idea (5.3).
/// - `SUPPORT_EXAMPLE_PUSH=1` turns on support notifications (permission after a ticket or a vote).
@main
struct SupportExampleApp: App {
    @UIApplicationDelegateAdaptor(ExampleAppDelegate.self) private var appDelegate

    init() {
        ExampleConfiguration.apply()
    }

    var body: some Scene {
        WindowGroup {
            ExampleSettingsView()
                .supportShakeToReport()
                .supportReplyBanner(isEnabled: ExampleConfiguration.showsBanner)
                .supportWhatsNew(isEnabled: ExampleConfiguration.showsWhatsNew)
        }
    }
}

enum ExampleConfiguration {
    static func apply(environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let key = environment["SUPPORT_EXAMPLE_PUBLIC_KEY"], !key.isEmpty {
            SupportKit.configure(appSlug: "example", publicKey: key)
        } else {
            SupportKit.configureDemo(appSlug: "example", failing: environment["SUPPORT_EXAMPLE_FAIL"] == "1")
        }
    }

    static var showsBanner: Bool { ProcessInfo.processInfo.environment["SUPPORT_EXAMPLE_BANNER"] != "0" }
    static var showsWhatsNew: Bool { ProcessInfo.processInfo.environment["SUPPORT_EXAMPLE_WHATSNEW"] == "1" }
    static var usesPush: Bool { ProcessInfo.processInfo.environment["SUPPORT_EXAMPLE_PUSH"] == "1" }

    static var initialDestination: SupportDestination? {
        switch ProcessInfo.processInfo.environment["SUPPORT_EXAMPLE_OPEN"] {
        case "hub": .hub
        case "problem": .problem
        case "idea": .idea
        case "question": .question
        case "ideas": .ideas
        case let value?: Int(value).map(SupportDestination.thread)
        case nil: nil
        }
    }
}

/// Home Screen quick actions go through a scene delegate: that's where iOS hands them over.
final class ExampleAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        SupportKit.registerQuickActions()
        if ExampleConfiguration.usesPush { SupportKit.enablePushNotifications() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        SupportKit.registerPushToken(deviceToken)
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = ExampleSceneDelegate.self
        return configuration
    }
}

final class ExampleSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { _ = SupportKit.handle(shortcutItem: item) }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(SupportKit.handle(shortcutItem: shortcutItem))
    }
}

struct ExampleSettingsView: View {
    @State private var destination = ExampleConfiguration.initialDestination

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SupportRow()
                } header: {
                    Text("Ready-made row")
                }
                Section("Straight to a screen") {
                    Button("Report a problem") { destination = .problem }
                        .accessibilityIdentifier("example.problem")
                    Button("Suggest a feature") { destination = .idea }
                        .accessibilityIdentifier("example.idea")
                    Button("All ideas") { destination = .ideas }
                        .accessibilityIdentifier("example.ideas")
                    Button("Open conversation #1042") { destination = .thread(1042) }
                        .accessibilityIdentifier("example.thread")
                }
                Section("From outside SwiftUI") {
                    Button("SupportKit.present(.question)") { SupportKit.present(.question) }
                        .accessibilityIdentifier("example.present")
                }
                Section("Your own button") {
                    SupportButton {
                        Label("Contact us", systemImage: "envelope")
                    }
                }
                Section {
                    SupportHelpfulCard(alwaysShows: true)
                        .listRowInsets(EdgeInsets())
                    Button("Record a success moment") { SupportKit.recordSuccessMoment() }
                        .accessibilityIdentifier("example.moment")
                } header: {
                    Text("Is it helping? (always shown here)")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SupportToolbarButton() }
            }
        }
        .supportSheet(item: $destination)
    }
}
