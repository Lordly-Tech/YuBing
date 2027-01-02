import Foundation

// Each account gets its own ephemeral session. Never forward a password,
// a Subsonic request or a music cookie to a redirected host.
private final class ServiceSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let origin: URL
    let credential: URLCredential?

    init(service: MusicService, password: String) {
        origin = service.url
        credential = service.kind.isFileServer && !service.username.isEmpty
            ? URLCredential(user: service.username, password: password, persistence: .none) : nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.host == origin.host, url.scheme == origin.scheme, url.port == origin.port,
              url.user == nil, url.password == nil, request.httpMethod == "GET", task.originalRequest?.httpMethod == "GET" else { return completionHandler(nil) }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(space.authenticationMethod) else {
            return completionHandler(.performDefaultHandling, nil)
        }
        guard let credential, space.proxyType == nil, space.host.lowercased() == origin.host?.lowercased(),
              space.protocol?.lowercased() == origin.scheme?.lowercased(),
              space.port == (origin.port ?? (origin.scheme == "https" ? 443 : 80)),
              challenge.previousFailureCount == 0 else { return completionHandler(.rejectProtectionSpace, nil) }
        completionHandler(.useCredential, credential)
    }
}

final class ServiceHTTP: @unchecked Sendable {
    private let session: URLSession
    private let base: URL
    init(_ service: MusicService, password: String) {
        base = service.url
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 1800
        session = URLSession(configuration: config, delegate: ServiceSessionDelegate(service: service, password: password), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    func request(_ path: String, _ query: [String: String] = [:]) throws -> URLRequest {
        guard var parts = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false) else { throw ServiceError.address }
        if !query.isEmpty {
            parts.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else { throw ServiceError.address }
        return URLRequest(url: url)
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw ServiceError.response }
        if [401, 403].contains(http.statusCode) { throw ServiceError.authentication }
        guard (200...299).contains(http.statusCode) else { throw ServiceError.http(http.statusCode) }
    }

    func data(_ request: URLRequest, limit: Int = 16 * 1024 * 1024) async throws -> Data {
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        try validate(response)
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= limit else { throw ServiceError.tooLarge }
        return try Data(contentsOf: url)
    }

    func replace(_ url: URL, with file: URL, entityTag: String) async throws {
        guard entityTag.hasPrefix("\""), entityTag.hasSuffix("\""), entityTag.count >= 2,
              !entityTag.dropFirst().dropLast().contains("\""),
              !entityTag.contains("\r"), !entityTag.contains("\n") else { throw TagWriteError.changed }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(entityTag, forHTTPHeaderField: "If-Match")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await session.upload(for: request, fromFile: file)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 412 { throw TagWriteError.changed }
        if status == 403 || status == 405 { throw CocoaError(.fileWriteNoPermission) }
        try validate(response)
        guard status == 200 || status == 204 else { throw TagWriteError.failed }
    }

    func download(_ request: URLRequest, to destination: URL) async throws {
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        try validate(response)
        guard response.mimeType != "text/html", response.mimeType != "application/json" else { throw ServiceError.response }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: url, to: destination)
    }
}
