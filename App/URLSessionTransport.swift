import Foundation
import PortalCastCore

/// Sends the core's requests. Redirects are handed back, not followed. Answers the server marks as
/// cacheable are kept on disk, 50 MB as on Android.
final class URLSessionTransport: NSObject, HTTPTransport, URLSessionTaskDelegate {
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .default) {
        configuration.timeoutIntervalForRequest = 30
        configuration.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 50 << 20)
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration)
        super.init()
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.url) else { throw ApiError.noServer }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: urlRequest, delegate: self)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ApiError.network(reason: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ApiError.network(reason: "") }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name] = value }
        }
        return HTTPResponse(status: http.statusCode, headers: headers, body: data)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
