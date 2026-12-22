import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Jellyfin 10.9+ backend behind `MediaServerProvider`.
///
/// Jellyfin's REST API is the Emby API served from the root (no `/emby` prefix: `/System/Info/Public`,
/// `/Users/AuthenticateByName`, `/Users/{id}/Items`, `/LiveTv/Channels`, `/Videos/{id}/master.m3u8`, ...) with the
/// `Authorization: MediaBrowser Client="RightBack TV", Device=..., DeviceId=..., Version=..., Token=...` header
/// (`X-Emby-Token` / `api_key` are also accepted). The adapter therefore wraps the shared `EmbyClient` REST engine pinned to
/// `MediaServerKind.jellyfin` and adds what is Jellyfin specific:
/// - capabilities that are never WBRB (a 404 or an unreachable probe cannot throw),
/// - PlaybackInfo with a Jellyfin `DeviceProfile` so live channels yield HLS (`TranscodingUrl` + `LiveStreamId`),
/// - the Multi-View 720p / 4 Mbps playback guardrail (`PlaybackProfile.multiView`).
///
/// `client` exposes the same VOD, EPG and reporting APIs that the tvOS app already uses with Emby.
public struct JellyfinAdapter: MediaServerProvider {
    public var kind: MediaServerKind { .jellyfin }
    public var connection: ServerConnection { client.connection }
    public var session: AuthSession? { client.session }

    /// The shared Emby-family REST engine (always `connection.kind == .jellyfin`).
    public let client: EmbyClient

    public init(
        connection: ServerConnection,
        session: AuthSession? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.client = EmbyClient(connection: Self.jellyfinConnection(from: connection), session: session, transport: transport)
    }

    /// Wraps an existing client, re-pinning it to Jellyfin.
    public init(client: EmbyClient) {
        self.init(connection: client.connection, session: client.session, transport: client.transport)
    }

    private static func jellyfinConnection(from connection: ServerConnection) -> ServerConnection {
        guard connection.kind != .jellyfin else { return connection }
        return ServerConnection(
            baseURL: connection.baseURL,
            kind: .jellyfin,
            clientName: connection.clientName,
            deviceName: connection.deviceName,
            deviceId: connection.deviceId,
            appVersion: connection.appVersion
        )
    }

    /// Returns a copy of this adapter authenticated with the given session.
    public func withSession(_ session: AuthSession) -> JellyfinAdapter {
        JellyfinAdapter(client: client.withSession(session))
    }

    // MARK: MediaServerProvider

    public func fetchPublicSystemInfo() async throws -> PublicSystemInfo {
        try await client.fetchPublicSystemInfo()
    }

    /// Jellyfin never has the WBRB plugin, so only the public system info is probed (and a failure is not an error).
    public func fetchCapabilities() async -> MediaServerCapabilities {
        await client.fetchCapabilities()
    }

    public func authenticate(username: String, password: String) async throws -> AuthenticationResult {
        try await client.authenticate(username: username, password: password)
    }

    public func fetchUserViews() async throws -> [MediaFolder] {
        try await client.fetchUserViews()
    }

    public func fetchContinueWatching(limit: Int) async throws -> [BaseItemDto] {
        try await client.fetchContinueWatching(limit: limit)
    }

    public func fetchLibraryItems(parentId: String?, limit: Int) async throws -> [BaseItemDto] {
        try await client.fetchLibraryItems(parentId: parentId, limit: limit)
    }

    public func fetchLiveTVChannels(limit: Int) async throws -> [LiveTVChannel] {
        try await client.fetchLiveTVChannels(limit: limit)
    }

    public func fetchLiveTVPrograms(channelIds: [String], limit: Int) async throws -> [LiveTVProgram] {
        try await client.fetchLiveTVPrograms(channelIds: channelIds, limit: limit)
    }

    public func fetchPrograms(
        channelIds: [String],
        startDate: Date,
        endDate: Date,
        userId: String?
    ) async throws -> [String: [LiveTVProgram]] {
        try await client.fetchPrograms(channelIds: channelIds, startDate: startDate, endDate: endDate, userId: userId)
    }

    public func hlsStreamURL(for itemId: String, mediaSourceId: String?) -> URL? {
        client.hlsStreamURL(for: itemId, mediaSourceId: mediaSourceId)
    }

    public func primaryImageURL(for itemId: String, tag: String?, maxWidth: Int) -> URL? {
        client.primaryImageURL(for: itemId, tag: tag, maxWidth: maxWidth)
    }

    // MARK: Jellyfin playback

    /// Resolves an HLS stream for a Live TV channel through Jellyfin's PlaybackInfo (POST with a DeviceProfile).
    /// Falls back to a hand-built `/Videos/{id}/master.m3u8` when Jellyfin returns no `TranscodingUrl`. If PlaybackInfo
    /// fails entirely, the raw (profile-limited) `hlsStreamURL` carrying `api_key` is returned as the last resort.
    public func resolveLiveChannelStream(
        channelId: String,
        profile: PlaybackProfile = .standard
    ) async -> LiveStreamResolution {
        guard let placeholder = client.hlsStreamURL(for: channelId, mediaSourceId: nil, profile: profile) else {
            return LiveStreamResolution(url: connection.baseURL, kind: .transportStreamFallback, note: "Invalid channel id.")
        }
        return await client.resolveLiveStream(lineupStreamURL: placeholder, embyChannelId: channelId, profile: profile)
    }

    /// Stream for one Multi-View quadrant: always capped by `PlaybackProfile.multiView` (720p, 4 Mbps, H.264 HLS).
    public func resolveMultiViewStream(channelId: String) async -> LiveStreamResolution {
        await resolveLiveChannelStream(channelId: channelId, profile: .multiView)
    }
}
