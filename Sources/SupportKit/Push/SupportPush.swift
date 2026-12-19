import Foundation
import os
import UIKit
import UserNotifications

/// The APNs environment a device token belongs to (`environment` of `POST /me/devices`).
public enum SupportPushEnvironment: String, Sendable {
    /// Development builds run from Xcode (and the Simulator).
    case sandbox
    /// TestFlight, App Store and ad hoc builds.
    case production
}

extension SupportKit {
    private static let pushEnvironmentOverride = OSAllocatedUnfairLock<SupportPushEnvironment?>(initialState: nil)

    /// Turns on support notifications: replies from the team and launches of ideas the person voted for.
    /// Call once at launch from an app with the Push Notifications capability. The package asks for
    /// permission only after the person sends a ticket or votes for an idea (never at launch), registers for
    /// remote notifications when allowed, and installs its own notification delegate if the app has none.
    @MainActor
    public static func enablePushNotifications() {
        SupportPushCenter.shared.enable()
    }

    /// Hand the APNs token over from `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`.
    /// The package sends it to support once the person has a conversation or a vote, and again when the
    /// token, the build or the language changes.
    @MainActor
    public static func registerPushToken(_ deviceToken: Data) {
        SupportPushCenter.shared.received(token: deviceToken)
    }

    /// Call from your `userNotificationCenter(_:didReceive:)`. Opens the conversation or the
    /// "You asked, we built it" sheet and returns `true` when the notification is the package's;
    /// returns `false` for the app's own notifications, so you handle those as before.
    @discardableResult
    public static func handleNotification(_ response: UNNotificationResponse) -> Bool {
        guard let payload = SupportPushPayload(userInfo: response.notification.request.content.userInfo) else { return false }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return true }
        Task { @MainActor in SupportPushCenter.shared.open(payload) }
        return true
    }

    /// Call from your `userNotificationCenter(_:willPresent:)`: how to show a support notification while
    /// the app is open, or `nil` when it isn't one of the package's.
    public static func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        guard SupportPushPayload(userInfo: notification.request.content.userInfo) != nil else { return nil }
        Task { @MainActor in await SupportCenter.shared.refresh(force: true) }
        return [.banner, .list, .sound]
    }

    /// Whether a notification's `userInfo` comes from support.
    public static func isSupportNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        SupportPushPayload(userInfo: userInfo) != nil
    }

    /// The APNs environment the token is registered for. By default it is read from the build's provisioning
    /// profile: `sandbox` for development builds and the Simulator, `production` for TestFlight and the
    /// App Store. Set it only to override that.
    public static var pushEnvironment: SupportPushEnvironment {
        get { pushEnvironmentOverride.withLock { $0 } ?? PushEnvironmentDetector.current }
        set { pushEnvironmentOverride.withLock { $0 = newValue } }
    }
}

/// What `POST /me/devices` registers.
struct PushDevice: Equatable, Sendable {
    var token: String
    var topic: String
    var environment: SupportPushEnvironment
    var locale: String?
    var appVersion: String?

    /// Anything that changes here means registering again.
    var fingerprint: String {
        [token, topic, environment.rawValue, locale ?? "", appVersion ?? ""].joined(separator: "|")
    }
}

/// The `support` dictionary the service puts next to `aps` (`api/services/push.go`).
enum SupportPushPayload: Equatable, Sendable {
    case ticketReply(number: Int)
    case ideaLaunched(id: Int)
    /// A kind this build doesn't know yet: it opens the hub.
    case other(kind: String)

    init?(userInfo: [AnyHashable: Any]) {
        guard let support = userInfo["support"] as? [String: Any], let kind = support["kind"] as? String else { return nil }
        switch kind {
        case "ticket_reply":
            guard let number = Self.int(support["ticket_number"]) else { self = .other(kind: kind); return }
            self = .ticketReply(number: number)
        case "idea_launched":
            guard let id = Self.int(support["roadmap_item_id"]) else { self = .other(kind: kind); return }
            self = .ideaLaunched(id: id)
        default:
            self = .other(kind: kind)
        }
    }

    var kind: String {
        switch self {
        case .ticketReply: "ticket_reply"
        case .ideaLaunched: "idea_launched"
        case .other(let kind): kind
        }
    }

    private static func int(_ value: Any?) -> Int? {
        switch value {
        case let number as Int: number
        case let number as NSNumber: number.intValue
        case let text as String: Int(text)
        default: nil
        }
    }
}

enum PushEnvironmentDetector {
    static let current: SupportPushEnvironment = {
        #if targetEnvironment(simulator)
        return .sandbox
        #else
        let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
        return environment(fromProvision: url.flatMap { try? Data(contentsOf: $0) })
        #endif
    }()

    /// App Store and TestFlight builds carry no `embedded.mobileprovision`: production. Otherwise the
    /// profile's `aps-environment` decides (`development` → sandbox).
    static func environment(fromProvision data: Data?) -> SupportPushEnvironment {
        guard let data,
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.upperBound..<text.endIndex),
              let xml = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let aps = entitlements["aps-environment"] as? String else {
            return .production
        }
        return aps == "development" ? .sandbox : .production
    }
}

/// What the package needs from the system: tests swap it.
protocol PushAuthorizing: Sendable {
    func status() async -> UNAuthorizationStatus
    func request() async -> Bool
    @MainActor func registerForRemoteNotifications()
}

struct SystemPushAuthorization: PushAuthorizing {
    func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func request() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @MainActor func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }
}

/// Permission, token and registration with support. The token goes to the server only once the
/// person has something to be notified about (a ticket or a vote) and is sent again when it changes.
@MainActor
final class SupportPushCenter {
    static let shared = SupportPushCenter()

    private(set) var isEnabled = false

    private let defaults: UserDefaults
    private let authorization: any PushAuthorizing
    private let backendProvider: @MainActor () -> (any SupportBackend)?
    private let appSlugProvider: @MainActor () -> String?
    private let deviceInfo: @MainActor (String) -> PushDevice
    private let now: () -> Date
    private let promptDelay: Duration
    private var syncing: Task<Void, Never>?
    private var delegate: SupportNotificationDelegate?

    static let resyncDays = 30

    private enum Key {
        static let engaged = "SupportKit.push.engaged"
        static let token = "SupportKit.push.token"
        static let registered = "SupportKit.push.registered"
        static let registeredToken = "SupportKit.push.registeredToken"
        static let registeredAt = "SupportKit.push.registeredAt"
        static let rejected = "SupportKit.push.rejected"
    }

    init(
        defaults: UserDefaults = .standard,
        authorization: any PushAuthorizing = SystemPushAuthorization(),
        backend: @escaping @MainActor () -> (any SupportBackend)? = { SupportKit.backend },
        appSlug: @escaping @MainActor () -> String? = { SupportKit.appSlug },
        device: @escaping @MainActor (String) -> PushDevice = SupportPushCenter.systemDevice,
        now: @escaping () -> Date = { Date() },
        promptDelay: Duration = .milliseconds(700)
    ) {
        self.defaults = defaults
        self.authorization = authorization
        self.backendProvider = backend
        self.appSlugProvider = appSlug
        self.deviceInfo = device
        self.now = now
        self.promptDelay = promptDelay
    }

    static func systemDevice(token: String) -> PushDevice {
        let info = Bundle.main.infoDictionary ?? [:]
        return PushDevice(
            token: token,
            topic: Bundle.main.bundleIdentifier ?? "",
            environment: SupportKit.pushEnvironment,
            locale: Locale.preferredLanguages.first,
            appVersion: info["CFBundleShortVersionString"] as? String
        )
    }

    var isEngaged: Bool { defaults.bool(forKey: Key.engaged) }
    var token: String? { defaults.string(forKey: Key.token) }

    func enable(installDelegate: Bool = true) {
        isEnabled = true
        if installDelegate, UNUserNotificationCenter.current().delegate == nil {
            let own = SupportNotificationDelegate()
            delegate = own
            UNUserNotificationCenter.current().delegate = own
        }
        Task { await registerIfAllowed() }
    }

    /// Already allowed (for example the app asked for its own reminders): ask APNs for the token.
    func registerIfAllowed() async {
        guard isEnabled else { return }
        switch await authorization.status() {
        case .authorized, .provisional, .ephemeral: authorization.registerForRemoteNotifications()
        default: break
        }
    }

    /// The person sent a ticket or voted (`prompt: true`), or the hub found earlier ones (`false`).
    /// The first time with permission undecided, iOS asks right after it.
    func engaged(prompt: Bool) async {
        let first = !isEngaged
        defaults.set(true, forKey: Key.engaged)
        guard isEnabled else { return }
        switch await authorization.status() {
        case .notDetermined:
            guard prompt else { return }
            try? await Task.sleep(for: promptDelay)
            let granted = await authorization.request()
            SupportKit.emit(.pushPermission(granted: granted))
            if granted { authorization.registerForRemoteNotifications() }
        case .authorized, .provisional, .ephemeral:
            if first || token == nil { authorization.registerForRemoteNotifications() }
            await sync()
        default:
            break
        }
    }

    @discardableResult
    func received(token data: Data) -> Task<Void, Never> {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        if !hex.isEmpty { defaults.set(hex, forKey: Key.token) }
        return Task { await sync() }
    }

    /// One registration at a time: each caller queues behind the one before and then finds it done,
    /// or registers what changed meanwhile (a new token).
    func sync() async {
        let previous = syncing
        let task = Task {
            await previous?.value
            await performSync()
        }
        syncing = task
        await task.value
        if syncing == task { syncing = nil }
    }

    /// Registers the token with support unless the same device was registered in the last 30 days.
    /// A token the server refuses (422) isn't sent again until something changes.
    private func performSync() async {
        guard isEngaged, let token, let backend = backendProvider() else { return }
        let device = deviceInfo(token)
        guard !device.topic.isEmpty else { return }
        let fingerprint = "\(appSlugProvider() ?? "")|\(device.fingerprint)"
        if defaults.string(forKey: Key.rejected) == fingerprint { return }
        if defaults.string(forKey: Key.registered) == fingerprint,
           let at = defaults.object(forKey: Key.registeredAt) as? Date,
           now().timeIntervalSince(at) < Double(Self.resyncDays) * 86_400 {
            return
        }
        do {
            try await backend.registerDevice(device)
        } catch SupportError.http(status: 422) {
            defaults.set(fingerprint, forKey: Key.rejected)
            return
        } catch {
            return
        }
        let previous = defaults.string(forKey: Key.registeredToken)
        defaults.set(fingerprint, forKey: Key.registered)
        defaults.set(token, forKey: Key.registeredToken)
        defaults.set(now(), forKey: Key.registeredAt)
        defaults.removeObject(forKey: Key.rejected)
        if let previous, previous != token {
            try? await backend.unregisterDevice(token: previous)
        }
    }

    func open(_ payload: SupportPushPayload) {
        SupportKit.emit(.pushOpened(kind: payload.kind))
        switch payload {
        case .ticketReply(let number):
            SupportPresenter.present(SupportFlowRequest(destination: .thread(number)))
        case .ideaLaunched(let id):
            Task { await WhatsNewPresenter.open(ideaID: id) }
        case .other:
            SupportPresenter.present(SupportFlowRequest(destination: .hub))
        }
    }
}

extension SupportKit {
    /// A ticket was sent or an idea voted: support has something to notify about.
    static func engaged(prompt: Bool = true) {
        Task { @MainActor in await SupportPushCenter.shared.engaged(prompt: prompt) }
    }
}

/// Installed only when the app has no notification delegate of its own.
final class SupportNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(SupportKit.presentationOptions(for: notification) ?? [.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        SupportKit.handleNotification(response)
        completionHandler()
    }
}
