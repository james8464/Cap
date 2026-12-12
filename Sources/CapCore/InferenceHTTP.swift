import Foundation

enum InferenceHTTP {
    static let requestTimeout: TimeInterval = 360
    private static let local = makeSession(loopback: true)
    private static let remote = makeSession(loopback: false)

    static func isLoopback(_ host: String?) -> Bool {
        switch host?.lowercased() {
        case "localhost", "127.0.0.1", "::1", "[::1]": true
        default: false
        }
    }

    static func session(for url: URL) -> URLSession {
        isLoopback(url.host) ? local : remote
    }

    static func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        guard let url = request.url else { throw URLError(.badURL) }
        do {
            let (data, response) = try await session(for: url).data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, http)
        } catch let error as URLError where error.code == .cancelled || Task.isCancelled {
            throw CancellationError()
        }
    }

    private static func makeSession(loopback: Bool) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = 420
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        if loopback { configuration.connectionProxyDictionary = [:] }
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
