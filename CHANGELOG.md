# Changelog

All notable changes to this package. Apps pin an exact version; see the README.

## 0.1.0 (2026-12-17)

First release.

### Added
- `SupportKit.configure(appSlug:publicKey:)` (anonymous mode: public key + device id in the Keychain, optional `purchaserID` and `entitlements`) and `SupportKit.configure(appSlug:urlProvider:unreadProvider:)` (account mode: the app's backend provides the single-use link).
- `.supportSheet(isPresented:)`, `SupportButton`, `SupportRow` (Settings row with unread badge) and `SupportView`: full-screen `WKWebView` with a plain top bar and an X, loading and error states with retry, file and camera uploads, pull to refresh, dark mode.
- Navigation restricted to the support host; other links and `mailto:`/`tel:` open outside the app.
- `SupportKit.unreadCount()` for badges (never throws).
- Package strings in 18 languages: en, es, es-AR, es-MX, pt-BR, de, fr, it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv.
- `Example/` host app with Keychain and UI tests.
