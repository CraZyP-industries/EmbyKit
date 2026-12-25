import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Emby 4.10+ REST API client conforming to `MediaServerProvider`.
///
/// This type is the shared REST engine for the Emby family of servers: Emby serves its API under `/emby`, Jellyfin serves
/// the same routes from the root. When `connection.kind == .jellyfin` every `/emby/...` path is sent without the prefix and the
/// request carries Jellyfin's `Authorization: MediaBrowser ...` header (see `JellyfinAdapter`).
public struct EmbyClient: MediaServerProvider {
    public let kind: MediaServerKind = .emby
    public let connection: ServerConnection
    public let session: AuthSession?

    let transport: any HTTPTransport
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

    /// Returns a copy of this client authenticated with the given session.
    public func withSession(_ session: AuthSession) -> EmbyClient {
        EmbyClient(connection: connection, session: session, transport: transport)
    }

    /// Builds a client whose `ServerConnection` uses a persisted per-install `deviceId` and a real device name.
    public static func forCurrentDevice(
        baseURL: URL,
        kind: MediaServerKind = .emby,
        clientName: String = "RightBack TV",
        deviceName: String? = nil,
        deviceId: String? = nil,
        appVersion: String = "1.0.0",
        session: AuthSession? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        defaults: UserDefaults = .standard
    ) -> EmbyClient {
        EmbyClient(
            connection: .forCurrentDevice(
                baseURL: baseURL,
                kind: kind,
                clientName: clientName,
                deviceName: deviceName,
                deviceId: deviceId,
                appVersion: appVersion,
                defaults: defaults
            ),
            session: session,
            transport: transport
        )
    }

    /// WebSocket URL for this client's connection and session (`/embywebsocket?api_key=&deviceId=`).
    public func webSocketURL() -> URL? {
        guard let token = session?.accessToken, !token.isEmpty else { return nil }
        return EmbyWebSocketURL.make(
            baseURL: connection.baseURL,
            apiKey: token,
            deviceId: connection.deviceId
        )
    }

    public func fetchPublicSystemInfo() async throws -> PublicSystemInfo {
        let request = try makeRequest(path: "/emby/System/Info/Public", requiresAuth: false)
        return try await sendAndDecode(PublicSystemInfo.self, request: request)
    }

    /// Backend capabilities. Never throws: an unreachable or unsupported probe (HTTP 404, decoding failure, network
    /// error) just means "no WBRB plugin". Emby probes the WBRB plugin; Jellyfin never has one and skips the probe.
    public func fetchCapabilities() async -> MediaServerCapabilities {
        let info = try? await fetchPublicSystemInfo()
        var rightBack: RightBackCapabilities?
        if connection.kind == .emby {
            let wbrb = RightBackClient(connection: connection, session: session, transport: transport)
            rightBack = (try? await wbrb.detectCapabilities()) ?? nil
        }
        return MediaServerCapabilities(
            kind: connection.kind,
            serverName: info?.serverName,
            version: info?.version,
            rightBack: rightBack
        )
    }

    public func authenticate(username: String, password: String) async throws -> AuthenticationResult {
        var request = try makeRequest(path: "/emby/Users/AuthenticateByName", method: "POST", requiresAuth: false)
        let payload = ["Username": username, "Pw": password]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await sendAndDecode(AuthenticationResult.self, request: request)
    }

    public func fetchUserViews() async throws -> [MediaFolder] {
        let session = try requireSession()
        let request = try makeRequest(path: "/emby/Users/\(session.userId)/Views")
        let response = try await sendAndDecode(ItemsResponse<MediaFolder>.self, request: request)
        return response.items
    }

    public func fetchContinueWatching(limit: Int = 20) async throws -> [BaseItemDto] {
        let session = try requireSession()
        let request = try makeRequest(
            path: "/emby/Users/\(session.userId)/Items/Resume",
            queryItems: [
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "Recursive", value: "true"),
                URLQueryItem(name: "Fields", value: "Overview,PrimaryImageAspectRatio"),
                URLQueryItem(name: "MediaTypes", value: "Video")
            ]
        )
        let response = try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request)
        return response.items
    }

    public func fetchLibraryItems(parentId: String? = nil, limit: Int = 40) async throws -> [BaseItemDto] {
        let session = try requireSession()
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "IncludeItemTypes", value: "Movie,Series,Episode"),
            URLQueryItem(name: "SortBy", value: "DateCreated,SortName"),
            URLQueryItem(name: "SortOrder", value: "Descending"),
            URLQueryItem(name: "Fields", value: "Overview,PrimaryImageAspectRatio")
        ]
        if let parentId, !parentId.isEmpty {
            queryItems.append(URLQueryItem(name: "ParentId", value: parentId))
        }
        let request = try makeRequest(path: "/emby/Users/\(session.userId)/Items", queryItems: queryItems)
        let response = try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request)
        return response.items
    }

    public func fetchLiveTVChannels(limit: Int = 200) async throws -> [LiveTVChannel] {
        let session = try requireSession()
        let request = try makeRequest(
            path: "/emby/LiveTv/Channels",
            queryItems: [
                URLQueryItem(name: "UserId", value: session.userId),
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "AddCurrentProgram", value: "true"),
                URLQueryItem(name: "EnableImages", value: "true")
            ]
        )
        let response = try await sendAndDecode(ItemsResponse<LiveTVChannel>.self, request: request)
        return response.items
    }

    public func fetchLiveTVPrograms(channelIds: [String], limit: Int = 100) async throws -> [LiveTVProgram] {
        let session = try requireSession()
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "UserId", value: session.userId),
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "HasAired", value: "false")
        ]
        if !channelIds.isEmpty {
            queryItems.append(URLQueryItem(name: "ChannelIds", value: channelIds.joined(separator: ",")))
        }
        let request = try makeRequest(path: "/emby/LiveTv/Programs", queryItems: queryItems)
        let response = try await sendAndDecode(ItemsResponse<LiveTVProgram>.self, request: request)
        return response.items
    }

    /// Builds an HLS master playlist URL for VOD or Live TV playback via AVPlayer.
    public func hlsStreamURL(for itemId: String, mediaSourceId: String? = nil) -> URL? {
        hlsStreamURL(for: itemId, mediaSourceId: mediaSourceId, profile: .standard)
    }

    /// HLS master playlist URL with the transcoding limits of `profile` (for example 720p at 4 Mbps in Multi-View).
    public func hlsStreamURL(for itemId: String, mediaSourceId: String?, profile: PlaybackProfile) -> URL? {
        guard let url = hlsStreamURLUnconstrained(for: itemId, mediaSourceId: mediaSourceId) else { return nil }
        return profile.applying(to: url)
    }

    private func hlsStreamURLUnconstrained(for itemId: String, mediaSourceId: String?) -> URL? {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "DeviceId", value: connection.deviceId),
            URLQueryItem(name: "VideoCodec", value: "h264,hevc"),
            URLQueryItem(name: "AudioCodec", value: "aac,ac3,eac3"),
            URLQueryItem(name: "SegmentContainer", value: "ts")
        ]
        if let mediaSourceId, !mediaSourceId.isEmpty {
            queryItems.append(URLQueryItem(name: "MediaSourceId", value: mediaSourceId))
        }
        if let token = session?.accessToken {
            queryItems.append(URLQueryItem(name: "api_key", value: token))
        }
        return buildURL(path: "/emby/Videos/\(itemId)/master.m3u8", queryItems: queryItems)
    }

    /// Builds a direct stream URL for containers natively supported on tvOS.
    public func directStreamURL(for itemId: String, container: String = "mp4") -> URL? {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "Static", value: "true"),
            URLQueryItem(name: "DeviceId", value: connection.deviceId)
        ]
        if let token = session?.accessToken {
            queryItems.append(URLQueryItem(name: "api_key", value: token))
        }
        return buildURL(path: "/emby/Videos/\(itemId)/stream.\(container)", queryItems: queryItems)
    }

    /// Builds a primary artwork URL for posters, channel logos, or episode thumbnails.
    public func primaryImageURL(for itemId: String, tag: String? = nil, maxWidth: Int = 600) -> URL? {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90")
        ]
        if let tag, !tag.isEmpty {
            queryItems.append(URLQueryItem(name: "tag", value: tag))
        }
        return buildURL(path: "/emby/Items/\(itemId)/Images/Primary", queryItems: queryItems)
    }

    // MARK: - Internal Helpers

    func requireSession() throws -> AuthSession {
        guard let session else {
            throw EmbyClientError.unauthenticated
        }
        return session
    }

    /// Emby serves its REST API under `/emby`; Jellyfin serves the identical routes from the root.
    func apiPath(_ path: String) -> String {
        guard connection.kind == .jellyfin else { return path }
        let lower = path.lowercased()
        if lower == "/emby" { return "/" }
        if lower.hasPrefix("/emby/") { return String(path.dropFirst("/emby".count)) }
        return path
    }

    func buildURL(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(url: connection.baseURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path ?? ""
        components?.path = basePath + apiPath(path)
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        return components?.url
    }

    /// Snappy timeout for ordinary JSON endpoints.
    public static let standardRequestTimeout: TimeInterval = 30
    /// Generous timeout for opening a live stream (`PlaybackInfo` + HLS playlists). A cold WBRB channel makes Emby run
    /// `ffprobe` first, which takes ~12–37 s, so this must comfortably exceed that.
    public static let liveStreamOpenTimeout: TimeInterval = 60

    func makeRequest(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        requiresAuth: Bool = true,
        timeout: TimeInterval = EmbyClient.standardRequestTimeout
    ) throws -> URLRequest {
        if requiresAuth, session == nil {
            throw EmbyClientError.unauthenticated
        }
        guard let url = buildURL(path: path, queryItems: queryItems) else {
            throw EmbyClientError.invalidURL(path)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            connection.authorizationHeader(accessToken: session?.accessToken),
            forHTTPHeaderField: connection.kind == .jellyfin ? "Authorization" : "X-Emby-Authorization"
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

    /// Sends a request that succeeds with an empty body (typical of Sessions control POSTs).
    func sendExpectingSuccess(_ request: URLRequest) async throws {
        let response = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw EmbyClientError.httpStatus(response.statusCode, String(data: response.data, encoding: .utf8))
        }
    }
}
