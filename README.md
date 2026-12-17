# SupportKit

One support entry point for every iOS app: a full-screen, native-framed web view of the central support widget (`https://soporte.fichai.com`), opened with a fresh single-use link every time.

- Full screen (`fullScreenCover`) with a plain top bar and an X. No glass capsules, no sheet.
- Two ways to get the link: **anonymous** apps ask the support API with a per-app public key; apps **with accounts** ask their own backend.
- Loading and error states with retry, file uploads (photos, camera, files), pull to refresh, light and dark.
- Navigation is locked to `soporte.fichai.com`: other links and `mailto:` open in Safari/Mail.
- Unread count for a badge: `SupportKit.unreadCount()`.
- 18 languages for the package's own strings.
- iOS 17+, Swift 6 strict concurrency, **no dependencies** (it does not import RevenueCat or Firebase).

## Install

In Xcode: File → Add Package Dependencies → `https://github.com/luquidiaz/SupportKit`, rule "Exact Version" (`0.1.0`). Add the `SupportKit` product to the app target.

## Integration in 5 minutes: apps without accounts (Endurance)

**1. Configure once at launch** (the `spp_…` key is public by design, it ships in the binary; get it from the support console for the app):

```swift
import SupportKit

@main
struct MyApp: App {
    init() {
        SupportKit.configure(appSlug: "fasting-timer", publicKey: AppConfig.Support.publicKey)
    }
    // ...
}
```

**2. Optional: tell support who is paying.** Pass RevenueCat's appUserID and the active entitlement ids whenever you have them. The package never imports RevenueCat:

```swift
SupportKit.setPurchaser(id: Purchases.shared.appUserID,
                        entitlements: Array(customerInfo.entitlements.active.keys))
```

**3. Add the entry point.** A Settings row, ready to use (icon, "Help & Support", unread badge, chevron):

```swift
Form {
    SupportRow()
}
```

Or your own button, or your own trigger:

```swift
SupportButton { Label("Contact us", systemImage: "envelope") }

Button("Help") { showSupport = true }
    .supportSheet(isPresented: $showSupport)
```

**4. Info.plist.** Add `NSCameraUsageDescription` (for example "Take a photo to attach to your support request."): the web view offers "Take Photo" when a ticket asks for an attachment, and without the key iOS closes the app when the person taps it. Choosing photos and files needs nothing. Add `NSMicrophoneUsageDescription` only if you expect people to attach videos with sound.

That's it. The device id is a UUID kept in the Keychain (it survives reinstalling the app), and the app version, build, iOS version, device model and the preferred language are sent with the request.

## Integration in 5 minutes: apps with accounts (WIP)

The app's backend creates the link (with the real user) and the app hands it over:

```swift
SupportKit.configure(
    appSlug: "wip",
    urlProvider: {
        // Runs every time support opens: the link is single use, never cache it.
        try await api.supportLink()          // returns https://soporte.fichai.com/sso?app=wip&token=spl_…
    },
    unreadProvider: {                         // optional, feeds the badge
        try await api.supportUnreadCount()
    }
)
```

Everything else is the same: `SupportRow()`, `SupportButton`, `.supportSheet(isPresented:)`, and the Info.plist keys. `setPurchaser` does nothing in this mode.

The link must be `https` on `soporte.fichai.com`; anything else is rejected before it loads, so a bug (or a hijacked backend) can't send the token elsewhere.

## API

```swift
enum SupportKit {
    static let version: String
    static func configure(appSlug: String, publicKey: String, purchaserID: String? = nil,
                          entitlements: [String]? = nil, environment: SupportEnvironment = .production)
    static func configure(appSlug: String, urlProvider: @escaping @Sendable () async throws -> URL,
                          unreadProvider: (@Sendable () async throws -> Int)? = nil,
                          environment: SupportEnvironment = .production)
    static func setPurchaser(id: String?, entitlements: [String]? = nil)
    static func unreadCount() async -> Int     // never throws; offline or not configured reads 0
    static var isConfigured: Bool { get }
    static var appSlug: String? { get }
}

extension View {
    func supportSheet(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil) -> some View
}
struct SupportButton<Label: View>: View { init(@ViewBuilder label: () -> Label) }
struct SupportRow: View { init(systemImage: String = "questionmark.bubble") }
struct SupportView: View { init() }            // the screen itself, if you present it yourself
struct SupportEnvironment { static let production; init(apiBaseURL: URL, webHost: String) }
enum SupportError: Error { notConfigured, invalidResponse, http(status:), untrustedURL, transport(URLError.Code) }
```

### The badge

`SupportRow` refreshes its own badge: on appear, when support closes and when the app becomes active. For a custom badge, call `await SupportKit.unreadCount()` at those same moments.

### Anonymous API contract

- `POST https://api.soporte.fichai.com/api/v1/public/sessions` with `Authorization: Bearer spp_…` and `{device_id, locale, platform: "ios", app_version, build, os_version, device_model, purchaser_id?, entitlements?}` → `201 {"url", "expires_at"}`.
- `GET https://api.soporte.fichai.com/api/v1/public/unread?device_id=<uuid>` → `{"unread": Int}`.

`entitlements` is sent as an array of strings.

## Behavior worth knowing

- The widget runs in a non-persistent web view: nothing is left on the device after closing, and each opening starts with a new session.
- The user agent ends with `SupportKit/<version> (<appSlug>)`.
- Pull to refresh reloads the current page (it is ignored while the single-use `/sso` page is still showing).
- Retrying after an error asks for a new link.
- Plain `http` is only accepted for `localhost` environments (staging and tests).

## Try it

`Example/SupportExample.xcodeproj` is a host app (generated from `Example/project.yml` with XcodeGen). No key is in the repo: set `SUPPORT_EXAMPLE_PUBLIC_KEY=spp_…` (anonymous mode) or `SUPPORT_EXAMPLE_URL=<a link you pasted>` in the scheme's environment variables; `SUPPORT_EXAMPLE_FAIL=1` shows the error state. `Sources/SupportKit/Demo/SupportPreviews.swift` has Xcode previews (loading, error, dark, row).

## Development

`swift build` does not work here (the package is iOS only and uses UIKit). Use Xcode:

```sh
xcodebuild -scheme SupportKit -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme SupportKit -destination 'platform=iOS Simulator,id=<udid>'
xcodebuild test -project Example/SupportExample.xcodeproj -scheme SupportExample \
  -destination 'platform=iOS Simulator,id=<udid>'   # Keychain tests + UI tests in an app host
```
