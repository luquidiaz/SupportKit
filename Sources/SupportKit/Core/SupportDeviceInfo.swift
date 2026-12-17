import Foundation

/// What the backend learns about the device and the build when it opens a session.
struct SupportDeviceInfo: Equatable, Sendable {
    var locale: String
    var appVersion: String
    var build: String
    var osVersion: String
    var deviceModel: String

    static func current(
        bundle: Bundle = .main,
        processInfo: ProcessInfo = .processInfo,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> SupportDeviceInfo {
        let info = bundle.infoDictionary ?? [:]
        return SupportDeviceInfo(
            locale: preferredLanguages.first ?? "en",
            appVersion: info["CFBundleShortVersionString"] as? String ?? "",
            build: info["CFBundleVersion"] as? String ?? "",
            osVersion: osVersionString(processInfo.operatingSystemVersion),
            deviceModel: hardwareIdentifier(environment: processInfo.environment)
        )
    }

    static func osVersionString(_ version: OperatingSystemVersion) -> String {
        var text = "\(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 { text += ".\(version.patchVersion)" }
        return text
    }

    /// `iPhone17,1` on a device; the simulated model on the simulator.
    static func hardwareIdentifier(environment: [String: String]) -> String {
        if let simulated = environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty {
            return simulated
        }
        var system = utsname()
        uname(&system)
        return Mirror(reflecting: system.machine).children.reduce(into: "") { result, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            result.append(Character(UnicodeScalar(UInt8(bitPattern: value))))
        }
    }
}
