import Foundation
import BlocksmithDomain

/// `URLSession`-backed `HTTPClient` implementation.
public final class URLSessionHTTPClient: HTTPClient, Sendable {
    private static let defaultUserAgent = "Blocksmith/0.1.0 (macOS; AppleSilicon)"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url, timeoutInterval: request.timeoutInterval)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        for (header, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: header)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MinecraftError.networkError(
                url: request.url.absoluteString,
                reason: error.localizedDescription
            )
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw MinecraftError.networkError(
                url: request.url.absoluteString,
                reason: "Unexpected non-HTTP response."
            )
        }

        var normalizedHeaders: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            if let keyString = key as? String, let valueString = value as? String {
                normalizedHeaders[keyString] = valueString
            }
        }

        return HTTPResponse(
            statusCode: httpResponse.statusCode,
            headers: normalizedHeaders,
            data: data
        )
    }
}
