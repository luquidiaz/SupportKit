import Foundation

/// The two public endpoints, authenticated with the app's public key (`spp_…`).
struct SupportAPIClient: Sendable {
    var baseURL: URL
    var publicKey: String
    var session: URLSession = .shared
    var timeout: TimeInterval = 20

    func createSession(_ body: SupportSessionRequest) async throws -> SupportSession {
        var request = makeRequest(path: "api/v1/public/sessions", query: [])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        do {
            return try JSONDecoder().decode(SupportSession.self, from: data)
        } catch {
            throw SupportError.invalidResponse
        }
    }

    func unread(deviceID: String) async throws -> Int {
        let request = makeRequest(path: "api/v1/public/unread", query: [URLQueryItem(name: "device_id", value: deviceID)])
        let data = try await send(request)
        struct Reply: Decodable { var unread: Int }
        do {
            return try JSONDecoder().decode(Reply.self, from: data).unread
        } catch {
            throw SupportError.invalidResponse
        }
    }

    private func makeRequest(path: String, query: [URLQueryItem]) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = timeout
        request.setValue("Bearer \(publicKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw SupportError.transport(error.code)
        }
        guard let http = response as? HTTPURLResponse else { throw SupportError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw SupportError.http(status: http.statusCode) }
        return data
    }
}
