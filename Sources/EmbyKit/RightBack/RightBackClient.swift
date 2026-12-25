import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for the We'll Be Right Back (WBRB) v1.1.0+ Emby companion plugin.
public struct RightBackClient: Sendable {
    public let connection: ServerConnection
    public let session: AuthSession?

    private let transport: any HTTPTransport
    private let decoder: JSONDecoder

    public init(
        connection: ServerConnection,
        session: AuthSession? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.connection = connection
        self.session = session
        self.transport = transport
        self.decoder = EmbyJSON.makeDecoder()
    }

    /// Probes `GET /emby/RightBack/Capabilities`.
    /// Returns `nil` gracefully on HTTP 404 so vanilla Emby or Jellyfin servers work without error.
    public func detectCapabilities() async throws -> RightBackCapabilities? {
        let request = try makeRequest(path: "/emby/RightBack/Capabilities")
        let response = try await transport.send(request)
        if response.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(response.statusCode) else {
            let body = String(data: response.data, encoding: .utf8)
            throw EmbyClientError.httpStatus(response.statusCode, body)
        }
        do {
            return try decoder.decode(RightBackCapabilities.self, from: response.data)
        } catch {
            throw EmbyClientError.decodingFailed(error.localizedDescription)
        }
    }

    /// Fetches the user-selectable FAST/IPTV proxy source catalog.
    public func fetchCatalog() async throws -> ProxyCatalogResponse {
        let request = try makeRequest(path: "/emby/RightBack/LiveTv/Proxy/Catalog")
        return try await sendAndDecode(ProxyCatalogResponse.self, request: request)
    }

    /// Fetches the unified WBRB client lineup with tier tags, health badges, and now/next EPG.
    public func fetchLineup(
        sources: [String]? = nil,
        dedupe: Bool? = nil,
        hideOffline: Bool? = nil,
        maxChannels: Int? = nil
    ) async throws -> ClientLineupResponse {
        var queryItems: [URLQueryItem] = []
        if let sources, !sources.isEmpty {
            queryItems.append(URLQueryItem(name: "sources", value: sources.joined(separator: ",")))
        }
        if let dedupe {
            queryItems.append(URLQueryItem(name: "dedupe", value: dedupe ? "true" : "false"))
        }
        if let hideOffline {
            queryItems.append(URLQueryItem(name: "hideOffline", value: hideOffline ? "true" : "false"))
        }
        if let maxChannels {
            queryItems.append(URLQueryItem(name: "maxChannels", value: String(maxChannels)))
        }
        var request = try makeRequest(path: "/emby/RightBack/Client/Lineup", queryItems: queryItems)
        // A cold deduped lineup (3,500 channels, ~2 MB) can take 25+ s while Emby is also serving library queries.
        request.timeoutInterval = 120
        return try await sendAndDecode(ClientLineupResponse.self, request: request)
    }

    /// Fetches Apple TV Top Shelf items (`limit` clamped by server to 1...30, default 12).
    public func fetchTopShelf(limit: Int = 12) async throws -> TopShelfResponse {
        let clamped = min(max(limit, 1), 30)
        let request = try makeRequest(
            path: "/emby/RightBack/Client/TopShelf",
            queryItems: [URLQueryItem(name: "limit", value: String(clamped))]
        )
        return try await sendAndDecode(TopShelfResponse.self, request: request)
    }

    /// Fetches periodic stream health check status and per-source/per-stream metrics.
    public func fetchHealth(
        source: String? = nil,
        onlyOffline: Bool? = nil
    ) async throws -> ClientHealthResponse {
        var queryItems: [URLQueryItem] = []
        if let source, !source.isEmpty {
            queryItems.append(URLQueryItem(name: "source", value: source))
        }
        if let onlyOffline {
            queryItems.append(URLQueryItem(name: "onlyOffline", value: onlyOffline ? "true" : "false"))
        }
        let request = try makeRequest(path: "/emby/RightBack/Client/Health", queryItems: queryItems)
        return try await sendAndDecode(ClientHealthResponse.self, request: request)
    }

    /// Builds the combined M3U playlist URL for external players or M3U consumers.
    public func combinedM3UURL(
        sources: [String]? = nil,
        dedupe: Bool? = nil,
        hideOffline: Bool? = nil,
        maxChannels: Int? = nil,
        includeApiKey: Bool = false
    ) -> URL? {
        var queryItems: [URLQueryItem] = []
        if let sources, !sources.isEmpty {
            queryItems.append(URLQueryItem(name: "sources", value: sources.joined(separator: ",")))
        }
        if let dedupe {
            queryItems.append(URLQueryItem(name: "dedupe", value: dedupe ? "true" : "false"))
        }
        if let hideOffline {
            queryItems.append(URLQueryItem(name: "hideOffline", value: hideOffline ? "true" : "false"))
        }
        if let maxChannels {
            queryItems.append(URLQueryItem(name: "maxChannels", value: String(maxChannels)))
        }
        if includeApiKey, let token = session?.accessToken {
            queryItems.append(URLQueryItem(name: "api_key", value: token))
        }
        return buildURL(path: "/emby/RightBack/LiveTv/Combined/channels.m3u", queryItems: queryItems)
    }

    /// Builds the merged XMLTV EPG guide URL (`hours` 1...72, default 24).
    public func combinedXMLTVURL(
        sources: [String]? = nil,
        hours: Int = 24,
        includeApiKey: Bool = false
    ) -> URL? {
        let clampedHours = min(max(hours, 1), 72)
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "hours", value: String(clampedHours))
        ]
        if let sources, !sources.isEmpty {
            queryItems.append(URLQueryItem(name: "sources", value: sources.joined(separator: ",")))
        }
        if includeApiKey, let token = session?.accessToken {
            queryItems.append(URLQueryItem(name: "api_key", value: token))
        }
        return buildURL(path: "/emby/RightBack/LiveTv/Combined/guide.xmltv", queryItems: queryItems)
    }

    // MARK: - On-demand broadcast (WBRB v1.13.1+)

    /// Starts a finite on-demand live-style broadcast session.
    /// `POST /emby/RightBack/OnDemand/Sessions`
    public func createOnDemandSession(_ request: OnDemandSessionRequest) async throws -> OnDemandSessionResponse {
        var urlRequest = try makeRequest(path: OnDemandURL.sessionsPath(), method: "POST")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)
        return try await sendAndDecode(OnDemandSessionResponse.self, request: urlRequest)
    }

    /// Fetches playback status for an on-demand session.
    /// `GET /emby/RightBack/OnDemand/{SessionId}`
    public func fetchOnDemandSessionStatus(sessionId: String) async throws -> OnDemandSessionStatus {
        let request = try makeRequest(path: "/emby\(OnDemandURL.statusPath(sessionId: sessionId))")
        return try await sendAndDecode(OnDemandSessionStatus.self, request: request)
    }

    /// Stops an on-demand session and releases its live-stream slot.
    /// `POST /emby/RightBack/OnDemand/{SessionId}/Stop`
    public func stopOnDemandSession(sessionId: String) async throws {
        let request = try makeRequest(path: "/emby\(OnDemandURL.stopPath(sessionId: sessionId))", method: "POST")
        try await sendExpectingSuccess(request)
    }

    /// Authenticated HLS playlist URL for an on-demand session.
    public func onDemandHlsURL(for session: OnDemandSessionResponse) -> URL? {
        session.resolvedHlsURL(baseURL: connection.baseURL, apiKey: sessionToken)
    }

    /// Authenticated MPEG-TS stream URL for an on-demand session.
    public func onDemandStreamURL(for session: OnDemandSessionResponse) -> URL? {
        session.resolvedStreamURL(baseURL: connection.baseURL, apiKey: sessionToken)
    }

    /// Authenticated one-item M3U URL for an on-demand session.
    public func onDemandM3uURL(for session: OnDemandSessionResponse) -> URL? {
        session.resolvedM3uURL(baseURL: connection.baseURL, apiKey: sessionToken)
    }

    private var sessionToken: String? { session?.accessToken }

    // MARK: - Helpers

    func buildURL(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(url: connection.baseURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path ?? ""
        components?.path = basePath + path
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        return components?.url
    }

    func getCablePresets(queryItems: [URLQueryItem]) async throws -> CablePresetsResponse {
        let request = try makeRequest(path: "/emby/RightBack/LiveTv/CablePresets", queryItems: queryItems)
        return try await sendAndDecode(CablePresetsResponse.self, request: request)
    }

    func postCablePresetsApply(_ body: CablePresetsApplyRequest) async throws -> CablePresetsApplyResponse {
        var request = try makeRequest(path: "/emby/RightBack/LiveTv/CablePresets/Apply", method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await sendAndDecode(CablePresetsApplyResponse.self, request: request)
    }

    func makeRequest(
        path: String,
        queryItems: [URLQueryItem] = [],
        method: String = "GET"
    ) throws -> URLRequest {
        guard let url = buildURL(path: path, queryItems: queryItems) else {
            throw EmbyClientError.invalidURL(path)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            connection.authorizationHeader(accessToken: session?.accessToken),
            forHTTPHeaderField: "X-Emby-Authorization"
        )
        if let token = session?.accessToken {
            request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
        return request
    }

    func sendAndDecode<T: Decodable>(_ type: T.Type, request: URLRequest) async throws -> T {
        let response = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let body = String(data: response.data, encoding: .utf8)
            throw EmbyClientError.httpStatus(response.statusCode, body)
        }
        do {
            return try decoder.decode(T.self, from: response.data)
        } catch {
            throw EmbyClientError.decodingFailed(error.localizedDescription)
        }
    }

    func sendExpectingSuccess(_ request: URLRequest) async throws {
        let response = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let body = String(data: response.data, encoding: .utf8)
            throw EmbyClientError.httpStatus(response.statusCode, body)
        }
    }
}
