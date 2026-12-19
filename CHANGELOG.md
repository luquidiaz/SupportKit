# Changelog

All notable changes to this package. Apps pin an exact version; see the README.

## 0.3.2 (2026-12-18)

Fixes a freeze in push registration. Every app on 0.3.0 or 0.3.1 that calls `enablePushNotifications()` should update. No API change; apps update without touching code.

### Fixed
- The app could freeze (main thread at 100% CPU, forever) when two push registrations overlapped. That happens when the APNs token arrives while `POST /me/devices` is still in flight, for example when someone who already allowed notifications sends their first ticket or votes, or at launch after an update while the hub opens. The second registration now waits for the first and then sends only what changed.
- Tests: the push center no longer reads the global app slug, so the Push suite doesn't fail at random when it runs in parallel with the entry point tests. New tests cover overlapping registrations and a change of app slug.

## 0.3.1 (2026-12-18)

The package no longer asks "Is <App> helping you?" before the review prompt: that filters reviews by sentiment (App Review guideline 5.6.1). No API change; apps update without touching code.

### Changed
- `recordSuccessMoment()` asks Apple for the App Store review prompt directly (`AppStore.requestReview(in:)`, `SKStoreReviewController` before iOS 18) when the rules are met: 3 moments, once per version, 90 days, never in the first session (`helpfulPromptRules`). It waits one second and needs a foreground scene. iOS decides whether the prompt shows. The review rules keep their own counters, separate from the card's.
- `SupportHelpfulCard` is now an optional "Tell us what you think" card ("Share feedback" / "Not now"). A tap opens the "Tell us more" form, which sends a ticket. It has no rating button and no path to the review prompt. Same visibility rules as before.
- The feedback sheet heading is now "What’s on your mind?" (it was "Sorry it’s not there yet").
- Strings: `feedbackCard.title`, `.subtitle`, `.action` and `.dismiss` in the 18 languages; `feedback.heading` retranslated. `helpful.title`, `.subtitle`, `.yes`, `.no`, `.later` and `.thanks` are gone.

### Events
- `support_review_requested` now means `recordSuccessMoment()` asked Apple for the review prompt. Before it fired after tapping "Yes" on the card.
- `support_helpful_shown` is unchanged (the card appeared).
- `support_helpful_answered`: `answer` is now `feedback` (opened the form) or `later` ("Not now"). `yes` and `no` are no longer sent and are deprecated in `SupportHelpfulAnswer`.
- `support_helpful_feedback_sent{reason}` is unchanged.

## 0.3.0 (2026-12-18)

Notifications, "You asked, we built it" and "Is <App> helping you?". Nothing from 0.2 changes: an app that updates without new calls works as before.

### Added
- Notifications: `enablePushNotifications()`, `registerPushToken(_:)`, `handleNotification(_:)`, `presentationOptions(for:)`, `isSupportNotification(_:)` and `pushEnvironment`.
  - Permission is asked after the first ticket, reply or vote, never at launch. If it's already granted, the package registers without asking.
  - The token goes to `POST /me/devices` once there's something to notify about. It's sent again when the token, build or language changes, and monthly. A replaced token is removed with `DELETE /me/devices/:token`.
  - The environment comes from the provisioning profile (sandbox in development and the Simulator, production in TestFlight and the App Store).
  - Tapping a reply opens the thread; tapping a launch opens "You asked, we built it". Without an app delegate for notifications, the package installs its own.
- `.supportWhatsNew(isEnabled:)`: shipped ideas the person voted for, once, only when this version has them. Closing it marks them as seen.
- `SupportHelpfulCard` and `recordSuccessMoment()`: after 3 moments, once per version, at most every 90 days, not in the first session (`helpfulPromptRules`). Yes → StoreKit `requestReview`. Not really → "Tell us more" with five reasons, sent as a ticket with `context`.
- `SupportKit.onEvent` with `SupportEvent` (`name` and `parameters` for analytics).
- 25 strings in the 18 languages. A test checks that the card never mentions ratings (guideline 5.6.1).

### Changed
- `SupportPresenter` presents any package screen (used by notifications).

## 0.2.0 (2026-12-18)

The web view is gone: support is now native SwiftUI, and the screens look like iOS Settings and Messages.

### Added
- Hub ("Help & Feedback"):
  - Report a problem, Suggest a feature, Ask a question.
  - Your conversations, with unread dots, previews and resolved ones collapsed.
  - Popular ideas with votes, and "New in <App>" for shipped ideas.
- Composer sheet:
  - The screenshot is attached and can be removed. Photo library and camera.
  - Optional email in anonymous mode.
  - For ideas, "Is it one of these?" shows similar ideas with inline votes while you type.
- Thread:
  - Messages-style bubbles, day separators and image thumbnails that open full screen.
  - A composer bar with photos, and pull to refresh.
  - "Did this solve it?": Yes closes the ticket and rates it; Not yet focuses the composer.
- Ideas list: grouped by In progress / Planned / Under review / Shipped, with search and a "+" button. Opening it marks launches as seen.
- Fast access:
  - `SupportToolbarButton`, `.supportShakeToReport()` and `.supportReplyBanner()`.
  - Home Screen quick actions (`registerQuickActions`, `handle(shortcutItem:)`).
  - `SupportKit.present(_:)` and `.supportSheet(item:)` with `SupportDestination`.
- `configure(appSlug:sessionTokenProvider:unreadProvider:)` for apps whose backend creates support sessions.
- `SupportKit.tint`, `SupportUnread`, `SupportHubView`, and `SupportRowPresentation` (`.sheet` / `.push`).
- Native sessions:
  - `POST /public/sessions` with `client: "native"`. The `sps_…` token is kept in the Keychain on this device only, and a new one is created after a 401 or when the purchaser, build or language changes.
  - It falls back to exchanging the 0.1 link when the server still answers with a URL.

### Changed
- `SupportRow` is now "Help & Feedback" and opens a sheet (or pushes with `presentation: .push`).
- `unreadCount()` also counts launched ideas you voted for.
- Photos are scaled down (long side 2048 px, JPEG) before upload.
- 67 strings in the same 18 languages, with plurals.

### Removed
- `WKWebView`, the full-screen cover and the navigation policy.
- `NSMicrophoneUsageDescription` is no longer needed.

## 0.1.0 (2026-12-17)

First release.

### Added
- `SupportKit.configure(appSlug:publicKey:)` (anonymous mode: public key + device id in the Keychain, optional `purchaserID` and `entitlements`) and `SupportKit.configure(appSlug:urlProvider:unreadProvider:)` (account mode: the app's backend provides the single-use link).
- `.supportSheet(isPresented:)`, `SupportButton`, `SupportRow` (Settings row with unread badge) and `SupportView`: full-screen `WKWebView` with a plain top bar and an X, loading and error states with retry, file and camera uploads, pull to refresh, dark mode.
- Navigation restricted to the support host; other links and `mailto:`/`tel:` open outside the app.
- `SupportKit.unreadCount()` for badges (never throws).
- Package strings in 18 languages: en, es, es-AR, es-MX, pt-BR, de, fr, it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv.
- `Example/` host app with Keychain and UI tests.
