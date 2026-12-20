import Foundation

/// Protocol abstracting media server operations so Emby and future Jellyfin adapters
/// can share the same tvOS UI and playback layers.
public protocol MediaServerProvider: Sendable {
    var kind: MediaServerKind { get }
    var connection: ServerConnection { get }
    var session: AuthSession? { get }

    func fetchPublicSystemInfo() async throws -> PublicSystemInfo
    func authenticate(username: String, password: String) async throws -> AuthenticationResult
    func fetchUserViews() async throws -> [MediaFolder]
    func fetchContinueWatching(limit: Int) async throws -> [BaseItemDto]
    func fetchLibraryItems(parentId: String?, limit: Int) async throws -> [BaseItemDto]
    func fetchLiveTVChannels(limit: Int) async throws -> [LiveTVChannel]
    func fetchLiveTVPrograms(channelIds: [String], limit: Int) async throws -> [LiveTVProgram]

    /// Fetches multi-hour Live TV schedules for many channels (batched), grouped by Emby channel id.
    func fetchPrograms(
        channelIds: [String],
        startDate: Date,
        endDate: Date,
        userId: String?
    ) async throws -> [String: [LiveTVProgram]]

    func hlsStreamURL(for itemId: String, mediaSourceId: String?) -> URL?
    func primaryImageURL(for itemId: String, tag: String?, maxWidth: Int) -> URL?
}
