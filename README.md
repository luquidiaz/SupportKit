# SupportKit

Help & Feedback for every iOS app, built natively in SwiftUI. It talks to the central support service (`https://api.soporte.fichai.com`).

- A **hub** that looks like iOS Settings. It has three actions (Report a problem, Suggest a feature, Ask a question), your conversations with unread dots, the most popular ideas with votes, and what shipped recently.
- A **composer** sheet. It attaches a screenshot and lets the person leave an optional email. When someone suggests an idea, it shows similar ideas as they type, so they can vote instead of filing a duplicate.
- **Threads** look like Messages. They have photos, pull to refresh, and a "Did this solve it?" prompt.
- An **Ideas** list grouped by status (In progress, Planned, Under review, Shipped), with search and votes.
- **Fast access**: a toolbar button with a badge, shake to report, a reply banner, Home Screen quick actions and `SupportKit.present(_:)`.
- **Notifications** (0.3): "Sofi replied" and "Your idea is live". Permission is asked after the person sends a ticket or votes, never at launch.
- **"You asked, we built it"** (0.3): after an update, a sheet shows the ideas the person voted for that shipped.
- **"Is <App> helping you?"** (0.3): a card after a few good moments. Yes opens Apple's rating prompt; Not really opens "Tell us more", which sends a ticket.
- Anonymous apps use a per-app public key. Apps with accounts get a session from their own backend.
- Offline and error states have a retry. Votes change on screen right away and go back if the server rejects them. Images are scaled down before upload.
- Strings in 18 languages, Dynamic Type, VoiceOver and dark mode. The app's tint is used throughout.
- iOS 17+, Swift 6 strict concurrency, **no dependencies**: it doesn't import RevenueCat or Firebase, and it has no web view.

## Install

In Xcode, go to File → Add Package Dependencies, enter `https://github.com/luquidiaz/SupportKit` and choose the rule "Exact Version" (`0.3.1`). Add the `SupportKit` product to the app target.

## Integration: apps without accounts (Endurance)

**1. Configure once at launch.** The `spp_…` key is public by design and ships in the binary. Get it from the support console for the app.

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

**2. Optional: tell support who is paying.** Pass RevenueCat's appUserID and the active entitlement ids whenever you have them:

```swift
SupportKit.setPurchaser(id: Purchases.shared.appUserID,
                        entitlements: Array(customerInfo.entitlements.active.keys))
```

**3. Replace the old "Contact support", "Suggest a feature" and "Send feedback" rows with one row:**

```swift
Form {
    SupportRow()          // "Help & Feedback", red unread badge, chevron; opens the hub as a sheet
}
```

**4. Info.plist.** `NSCameraUsageDescription` is required (for example, "Take a photo to attach to your support request."). The composer and threads offer "Take Photo" only when the key is present, so a missing key hides the option and never crashes the app. Choosing photos needs no key because `PhotosPicker` runs out of process. No microphone key is needed.

The device id is a UUID kept in the Keychain, so it survives reinstalling the app. The session (`sps_…`, 30 days) is also kept in the Keychain on this device only, and a new one is created after a 401. Each session carries the app version, build, iOS version, device model, preferred language and purchaser.

## Integration: apps with accounts (WIP)

Your backend creates the support session for the signed-in person, and the package asks for it when there is none or after a 401:

```swift
SupportKit.configure(
    appSlug: "wip",
    sessionTokenProvider: { try await api.supportSessionToken() },  // returns "sps_…"
    unreadProvider: nil                                              // optional; without it the badge asks the API
)
```

Until WIP's backend can create native sessions, the 0.1 contract still works. Return the single-use link and the package exchanges it for a session through `POST /api/v1/sessions/exchange`:

```swift
SupportKit.configure(appSlug: "wip", urlProvider: { try await api.supportLink() })
```

In accounts mode there is no email field (support already knows the person), and the token is kept in memory only.

## Fast access

```swift
// A toolbar button with an unread dot.
.toolbar { ToolbarItem(placement: .topBarTrailing) { SupportToolbarButton() } }

// Shaking the phone opens "Report a problem" with a screenshot attached (which the person can remove). Opt-in, on the root view.
ContentView().supportShakeToReport()

// When the app comes to the foreground, a banner says "Sofi replied: …". Tapping it opens the thread.
// Swiping it up dismisses it. Each reply is announced once.
ContentView().supportReplyBanner()

// Open any screen from SwiftUI...
@State private var destination: SupportDestination?
Button("Report a bug") { destination = .problem }
    .supportSheet(item: $destination)

// ...or from anywhere (UIKit, notifications, a deep link): it presents on the top view controller.
SupportKit.present(.idea)       // .hub, .problem, .idea, .question, .ideas, .thread(1042)
```

**Home Screen quick actions** ("Send feedback" and "Suggest a feature"). Register them at launch; the app's own quick actions are kept. iOS hands quick actions to the scene delegate:

```swift
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SupportKit.registerQuickActions()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { _ = SupportKit.handle(shortcutItem: item) }   // cold launch
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(SupportKit.handle(shortcutItem: item))                           // already running
    }
}
// In the App: @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
```

`SupportKit.handle(shortcutItem:)` returns `false` for quick actions that aren't SupportKit's.

**Shake caveat.** Shake detection overrides `UIWindow.motionEnded(_:with:)` and posts a notification, which only `.supportShakeToReport()` listens to. If your app overrides `motionEnded` in its own `UIWindow` subclass, call `super` there.

## Notifications (0.3)

Turn on the Push Notifications capability in the app target (it adds `aps-environment` to the entitlements). Then:

```swift
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SupportKit.enablePushNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        SupportKit.registerPushToken(deviceToken)
    }
}
```

- **Permission.** The package asks only after the person sends a ticket, writes in a conversation or votes for an idea, and never at launch. If the app already has permission (for example, for its own reminders), it doesn't ask again: it registers right away. If the person said no, it never asks.
- **Token.** It goes to support (`POST /me/devices`, with the bundle id as the topic) once the person has a conversation or a vote. It's sent again when the token, the build or the language changes, and once a month. A replaced token is removed. A token the server refuses (`422 topic_not_allowed`: the bundle id isn't in the app's `ios_bundle_ids`) isn't sent again until something changes.
- **Environment.** It comes from the build's provisioning profile: `sandbox` for development builds and the Simulator, `production` for TestFlight and the App Store. `SupportKit.pushEnvironment` overrides it.
- **Tapping a notification.** A reply opens the conversation. A launched idea opens "You asked, we built it", or the ideas list if this build doesn't have it yet.

If the app has no notification delegate, the package installs its own. If the app already has one (for local reminders), chain it. Your own notifications keep working, because both calls return `nil`/`false` for anything that isn't support's:

```swift
func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
    -> UNNotificationPresentationOptions {
    SupportKit.presentationOptions(for: notification) ?? [.banner, .sound, .list]
}

func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    if SupportKit.handleNotification(response) { return }
    // …your own notifications
}
```

## "You asked, we built it" (0.3)

```swift
RootView()
    .supportWhatsNew(isEnabled: hasFinishedOnboarding)
```

When the app opens or comes back, and support says ideas the person voted for have shipped since they last looked (`/me/unread` `launches`), the package shows them once in a sheet: "Fasting Timer 5.6 includes an idea you voted for", with each idea, its votes and its version. It only shows ideas whose `launched_version` is this version or earlier, so nobody reads about something they don't have yet. It never covers another sheet, a paywall or a support screen, and it checks at most every 10 minutes. Closing it marks the ideas as seen on this device. When every pending launch was shown, it also tells the server (`POST /roadmap/seen`), which clears them from the badge.

## Review prompt and feedback card (0.3, reworked in 0.3.1)

```swift
// Each time the person gets value: a fast completed, a workout logged, a PDF exported.
SupportKit.recordSuccessMoment()

// Optional, on the screen of that moment. It only takes space when it's due.
SupportHelpfulCard()
```

- **Review prompt**: `recordSuccessMoment()` asks Apple for the App Store review prompt (`AppStore.requestReview`, `SKStoreReviewController` before iOS 18) when the rules are met: 3 moments, once per app version, at most every 90 days, never in the first session after install. The package asks directly, one second after the moment, with no question of its own first (App Review guideline 5.6.1). iOS decides whether the prompt appears. The app doesn't change any call.
- **Card**: "Tell us what you think", with "Share feedback" and "Not now". The tap opens "Tell us more" with chips (Missing a feature, Something's broken, Too expensive, Hard to use, Other) and a text field. It sends a ticket of the matching type (`feature`, `bug` or `support`) with `context: {source: "helpful_prompt", reason}`. "Not now" hides it. The card has no rating button and no route to the review prompt, and a test checks that its strings never mention ratings, reviews or stars in all 18 languages.
- Both follow `SupportKit.helpfulPromptRules = SupportHelpfulPromptRules(minimumMoments:cooldownDays:skipsFirstSession:)`, each with its own counters: the review prompt counts from the moment, the card counts as shown when it appears.
- Don't put the card inside the onboarding or next to a paywall. If the app already asks for ratings by itself, remove that automatic request: `recordSuccessMoment()` replaces it. A manual "Rate the app" row in Settings can stay.

## Analytics events (0.3)

```swift
SupportKit.onEvent = { event in Analytics.log(event.name, event.parameters) }
```

`support_push_permission{granted}`, `support_push_opened{kind}`, `support_whats_new_shown{count}`, `support_helpful_shown` (the card appeared), `support_helpful_answered{answer: feedback|later}`, `support_review_requested` (the package asked Apple for the review prompt, from `recordSuccessMoment()`) and `support_helpful_feedback_sent{reason}`. Since 0.3.1 `answer` is never `yes` or `no`.

## API

```swift
enum SupportKit {
    static let version: String
    static func configure(appSlug:publicKey:purchaserID:entitlements:environment:)     // anonymous
    static func configure(appSlug:sessionTokenProvider:unreadProvider:environment:)    // accounts
    static func configure(appSlug:urlProvider:unreadProvider:environment:)             // accounts, 0.1 link
    static func setPurchaser(id:entitlements:)
    static var tint: Color?                     // nil: the app's AccentColor / .tint above the sheet
    static var isConfigured: Bool
    static var appSlug: String?
    static func unreadCount() async -> Int      // replies + launches of ideas you voted for; never throws
    @MainActor static func present(_ destination: SupportDestination)
    @MainActor static func registerQuickActions(_ actions: [SupportQuickAction] = .allCases)
    @MainActor static func handle(shortcutItem: UIApplicationShortcutItem) -> Bool
    // 0.3
    @MainActor static func enablePushNotifications()
    @MainActor static func registerPushToken(_ deviceToken: Data)
    static func handleNotification(_ response: UNNotificationResponse) -> Bool
    static func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions?
    static func isSupportNotification(_ userInfo: [AnyHashable: Any]) -> Bool
    static var pushEnvironment: SupportPushEnvironment    // .sandbox / .production; detected by default
    static func recordSuccessMoment()
    static var helpfulPromptRules: SupportHelpfulPromptRules
    static var onEvent: (@Sendable (SupportEvent) -> Void)?
}

enum SupportDestination { hub, problem, idea, question, ideas, thread(Int) }
enum SupportQuickAction { sendFeedback, suggestFeature }
struct SupportUnread { total, replies, launches }

View.supportSheet(isPresented:onDismiss:)           // the hub
View.supportSheet(item: Binding<SupportDestination?>, onDismiss:)
View.supportShakeToReport(isEnabled:)
View.supportReplyBanner(isEnabled:)
SupportRow(systemImage:presentation:)               // .sheet (default) or .push inside your NavigationStack
SupportToolbarButton(systemImage:)
SupportButton { label }                             // your own label; opens the hub
SupportView()                                       // the hub flow, if you present it yourself
SupportHubView()                                    // the hub content only, for your own NavigationStack
View.supportWhatsNew(isEnabled:)                    // 0.3
SupportHelpfulCard()                                // 0.3
```

`SupportRow` and `SupportToolbarButton` refresh the badge on appear, when support closes and when the app becomes active. Refreshes are shared and throttled to one every 5 seconds. For a custom badge, call `await SupportKit.unreadCount()`.

The badge counts the team's unread replies plus ideas you voted for that shipped since you last looked. Those launches stop counting once the hub's "New in…" section or the Ideas screen has been shown.

## API contract

Base: `https://api.soporte.fichai.com/api/v1`. All calls send `Authorization: Bearer sps_…` and `Accept-Language`.

| Call | Used for |
|------|----------|
| `POST /public/sessions` with `Bearer spp_…` and `{device_id, client: "native", platform: "ios", locale, app_version, build, os_version, device_model, purchaser_id?, entitlements?}` | `201 {session_token, expires_at, locale, country}`. If the server answers with `{url}` instead (0.1), the package exchanges it through `POST /sessions/exchange` |
| `GET /me`, `GET /me/unread` → `{unread, tickets, launches}` | email prefill; badge |
| `GET /tickets?status=open\|closed`, `GET /tickets/:n` | hub, thread (only public messages are shown) |
| `POST /tickets {type: bug\|feature\|support, title, description, attachment_ids, contact_email?}` | composer. The title is the first line of the message. Ideas are sent as `feature` tickets |
| `POST /tickets/:n/comments {content, attachment_ids}`, `/read`, `/close`, `/reopen`, `/csat {score: 3}` | thread. "Yes, thanks" closes the ticket and then rates it 3 (the API scale is 1–3) |
| `POST /attachments {filename, mimetype, size, ticket_number?}`, then `PUT upload_url` with `upload_headers` | photos, as JPEG with the long side at most 2048 px |
| `GET /tickets/:n/attachments/:id?format=json` → `{url}` | thumbnails and full screen |
| `GET /roadmap`, `GET /roadmap/similar?q=&limit=5`, `POST`/`DELETE /roadmap/:id/vote`, `POST /roadmap/seen` | ideas, similar ideas while typing (after a 300 ms pause, from 3 characters), votes, launches seen. "You asked, we built it" reads `launched_version` and `release_url` |
| `POST /me/devices {token, topic, environment, platform: "ios", locale, app_version}`, `DELETE /me/devices/:token` | notifications (0.3). `topic` is the bundle id |
| `POST /tickets {…, context: {source: "helpful_prompt", reason}}` | "Tell us more" (0.3) |

Notification payloads (`api/services/push.go`) carry `support: {kind: "ticket_reply", app, ticket_number, comment_id}` or `support: {kind: "idea_launched", app, roadmap_item_id}` next to `aps`.

On an older server, `/me/unread` falls back to adding up the tickets' `unread_count`. `/roadmap/similar` falls back to matching against the ideas list on the device, and `/roadmap/seen` is skipped. If the session can't read ideas (403/404), the idea sections hide. A `429 rate_limited` on a vote puts the vote back.

## Try it

`Example/SupportExample.xcodeproj` is a host app, generated from `Example/project.yml` with XcodeGen. By default it runs on an in-memory demo service, with no network and no key. Set these environment variables in the scheme:

- `SUPPORT_EXAMPLE_PUBLIC_KEY=spp_…` runs anonymous mode against the real API.
- `SUPPORT_EXAMPLE_FAIL=1` runs the demo offline.
- `SUPPORT_EXAMPLE_OPEN=hub|problem|idea|question|ideas|<number>` opens that screen at launch.
- `SUPPORT_EXAMPLE_BANNER=0` turns off the reply banner.
- `SUPPORT_EXAMPLE_WHATSNEW=1` shows "You asked, we built it" for the demo's shipped idea.
- `SUPPORT_EXAMPLE_PUSH=1` turns on notifications (the Example has no push capability, so this only tries the permission flow).

The Settings screen also always shows the "Is it helping?" card.

`Sources/SupportKit/Demo/SupportPreviews.swift` has Xcode previews: hub, dark, offline, idea composer, thread, row and toolbar, "You asked, we built it", the "Is it helping?" card and "Tell us more".

## Development

`swift build` doesn't work here because the package is iOS-only and uses UIKit. Use Xcode with one simulator:

```sh
xcodebuild -scheme SupportKit -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme SupportKit -destination 'platform=iOS Simulator,id=<udid>'
xcodebuild test -project Example/SupportExample.xcodeproj -scheme SupportExample \
  -destination 'platform=iOS Simulator,id=<udid>'   # Keychain tests + UI tests in an app host
```
