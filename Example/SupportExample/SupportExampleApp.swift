import SupportKit
import SwiftUI

/// Host app to try the package by hand and to run its UI tests.
///
/// No real key lives here. Pick a mode with environment variables (Scheme → Run → Arguments):
/// - `SUPPORT_EXAMPLE_PUBLIC_KEY=spp_…` anonymous mode against the real API.
/// - `SUPPORT_EXAMPLE_URL=https://soporte.fichai.com/sso?app=…&token=spl_…` account mode with a link you pasted
///   (single use: it works once).
/// - `SUPPORT_EXAMPLE_FAIL=1` account mode whose provider throws, to see the error state.
@main
struct SupportExampleApp: App {
    init() {
        ExampleConfiguration.apply()
    }

    var body: some Scene {
        WindowGroup {
            ExampleSettingsView()
        }
    }
}

enum ExampleConfiguration {
    struct Failure: Error {}

    static func apply(environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let key = environment["SUPPORT_EXAMPLE_PUBLIC_KEY"], !key.isEmpty {
            SupportKit.configure(appSlug: "example", publicKey: key)
        } else if environment["SUPPORT_EXAMPLE_FAIL"] == "1" {
            SupportKit.configure(appSlug: "example", urlProvider: { throw Failure() })
        } else {
            let link = environment["SUPPORT_EXAMPLE_URL"] ?? "https://soporte.fichai.com/sso?app=example&token=spl_REPLACE_ME"
            SupportKit.configure(appSlug: "example", urlProvider: { URL(string: link)! })
        }
    }
}

struct ExampleSettingsView: View {
    @State private var showSupport = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Ready-made row") {
                    SupportRow()
                }
                Section("Your own button") {
                    SupportButton {
                        Label("Contact us", systemImage: "envelope")
                    }
                }
                Section("Your own trigger") {
                    Button("Open support") { showSupport = true }
                        .accessibilityIdentifier("example.open")
                }
            }
            .navigationTitle("Settings")
        }
        .supportSheet(isPresented: $showSupport)
    }
}
