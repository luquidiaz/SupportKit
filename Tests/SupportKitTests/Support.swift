import Foundation
@testable import SupportKit

/// Answers every request of a session built with `makeSession()`. One shared handler,
/// so every suite that uses it is `.serialized` and lives in `NetworkTests.swift`.
final class MockURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    nonisolated(unsafe) static var handler: Handler?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func reset() {
        handler = nil
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var captured = request
        if captured.httpBody == nil, let stream = captured.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            captured.httpBody = data
        }
        Self.requests.append(captured)
        do {
            guard let handler = Self.handler else { throw URLError(.badServerResponse) }
            let (response, data) = try handler(captured)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func reply(_ status: Int, _ json: String, for request: URLRequest) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }
}

final class InMemoryDeviceIDStore: DeviceIDStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private(set) var saveCount = 0

    init(_ value: String? = nil) { self.value = value }

    func load() -> String? { lock.withLock { value } }

    func save(_ id: String) -> Bool {
        lock.withLock {
            value = id
            saveCount += 1
            return true
        }
    }
}

extension SupportDeviceInfo {
    static let fixture = SupportDeviceInfo(
        locale: "es-AR", appVersion: "2.3.1", build: "45", osVersion: "26.1", deviceModel: "iPhone17,1"
    )
}
