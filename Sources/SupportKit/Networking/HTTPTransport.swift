import Foundation

/// Builds and sends requests to the support API. No auth logic here: callers pass the bearer.
struct HTTPTransport: Sendable {
    var baseURL: URL
    var session: URLSession = .shared
    var userAgent: String = "SupportKit/\(SupportKit.version)"
    var timeout: TimeInterval = 20

    func url(_ path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        return components.url!
    }

    func request(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        json: (any Encodable)? = nil,
        bearer: String?
    ) throws -> URLRequest {
        var request = URLRequest(url: url(path, query: query))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let language = Locale.preferredLanguages.first {
            request.setValue(language, forHTTPHeaderField: "Accept-Language")
        }
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(json)
        }
        return request
    }

    /// Sends and maps failures: no answer → `.transport`, non-2xx → `.http(status:)`.
    @discardableResult
    func send(_ request: URLRequest) async throws -> Data {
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

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw SupportError.invalidResponse
        }
    }
}
