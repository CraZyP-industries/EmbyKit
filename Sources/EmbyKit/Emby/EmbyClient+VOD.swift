import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Artwork

/// Emby image categories used by the On Demand UI.
public enum VODImageType: String, Sendable, Equatable, Hashable {
    case primary = "Primary"
    case backdrop = "Backdrop"
    case thumb = "Thumb"
    case logo = "Logo"
    case banner = "Banner"
}

/// The shape of artwork a card wants.
public enum VODArtworkStyle: Sendable, Equatable, Hashable {
    /// Portrait poster (2:3).
    case poster
    /// 16:9 card: Thumb → Backdrop → episode still → poster.
    case landscape
    /// Hero backdrop for detail screens.
    case backdrop
}

// MARK: - Playback resolution & reporting models

/// How a VOD item reaches `AVPlayer`.
public enum VODPlayMethod: String, Sendable, Equatable {
    /// Static file served as-is (mp4/m4v/mov with H.264/HEVC + AAC/AC3/E-AC3).
    case directStream = "DirectStream"
    /// Server remux / direct play of the original file (typical Live TV `PlayMethod`).
    case directPlay = "DirectPlay"
    /// Emby-produced HLS (`master.m3u8`) for containers/codecs tvOS cannot play natively.
    case transcode = "Transcode"
}

/// A playable VOD stream. `url` carries `api_key` and must never be logged, persisted or shared with other hosts.
public struct VODStream: Sendable, Equatable {
    public let itemId: String
    public let url: URL
    public let mediaSourceId: String
    public let playSessionId: String?
    public let playMethod: VODPlayMethod
    /// Saved resume position; the player seeks to it after the item is ready.
    public let resumePositionTicks: Int64

    public init(itemId: String, url: URL, mediaSourceId: String, playSessionId: String?,
                playMethod: VODPlayMethod, resumePositionTicks: Int64 = 0) {
        self.itemId = itemId
        self.url = url
        self.mediaSourceId = mediaSourceId
        self.playSessionId = playSessionId
        self.playMethod = playMethod
        self.resumePositionTicks = resumePositionTicks
    }

    public var resumePositionSeconds: TimeInterval { TimeInterval(resumePositionTicks) / 10_000_000.0 }
}

/// `POST /emby/Items/{id}/PlaybackInfo` response.
struct VODPlaybackInfoResponse: Decodable, Sendable {
    let mediaSources: [MediaSourceDto]
    let playSessionId: String?

    enum CodingKeys: String, CodingKey {
        case mediaSources = "MediaSources"
        case playSessionId = "PlaySessionId"
    }
}

/// Payload for `/Sessions/Playing`, `/Sessions/Playing/Progress` and `/Sessions/Playing/Stopped`.
public struct PlaybackReport: Sendable, Equatable {
    public let itemId: String
    public let mediaSourceId: String?
    public let playSessionId: String?
    public let liveStreamId: String?
    public let positionTicks: Int64
    public let isPaused: Bool
    public let canSeek: Bool
    public let playMethod: VODPlayMethod

    public init(itemId: String, mediaSourceId: String? = nil, playSessionId: String? = nil,
                positionTicks: Int64 = 0, isPaused: Bool = false, playMethod: VODPlayMethod = .directStream,
                liveStreamId: String? = nil, canSeek: Bool = true) {
        self.itemId = itemId
        self.mediaSourceId = mediaSourceId
        self.playSessionId = playSessionId
        self.liveStreamId = liveStreamId
        self.positionTicks = max(0, positionTicks)
        self.isPaused = isPaused
        self.canSeek = canSeek
        self.playMethod = playMethod
    }

    public init(stream: VODStream, positionSeconds: TimeInterval, isPaused: Bool = false) {
        self.init(itemId: stream.itemId, mediaSourceId: stream.mediaSourceId, playSessionId: stream.playSessionId,
                  positionTicks: Int64(max(0, positionSeconds) * 10_000_000), isPaused: isPaused,
                  playMethod: stream.playMethod)
    }

    /// Live TV playback report. `itemId` is the Emby channel id; Live TV streams are not seekable.
    public static func liveTV(
        itemId: String,
        mediaSourceId: String? = nil,
        liveStreamId: String? = nil,
        playSessionId: String? = nil,
        playMethod: VODPlayMethod = .directStream,
        isPaused: Bool = false,
        positionTicks: Int64 = 0,
        canSeek: Bool = false
    ) -> PlaybackReport {
        PlaybackReport(
            itemId: itemId,
            mediaSourceId: mediaSourceId,
            playSessionId: playSessionId,
            positionTicks: positionTicks,
            isPaused: isPaused,
            playMethod: playMethod,
            liveStreamId: liveStreamId,
            canSeek: canSeek
        )
    }

    var jsonObject: [String: Any] {
        var object: [String: Any] = [
            "ItemId": itemId,
            "PositionTicks": positionTicks,
            "IsPaused": isPaused,
            "IsMuted": false,
            "CanSeek": canSeek,
            "PlayMethod": playMethod.rawValue
        ]
        if let mediaSourceId { object["MediaSourceId"] = mediaSourceId }
        if let playSessionId { object["PlaySessionId"] = playSessionId }
        if let liveStreamId { object["LiveStreamId"] = liveStreamId }
        return object
    }
}

// MARK: - EmbyClient VOD API

extension EmbyClient {
    static let vodListFields = "Overview,PrimaryImageAspectRatio,ProductionYear,OfficialRating,CommunityRating,Genres"

    /// `GET /emby/Users/{userId}/Views` — Movies, TV shows, Collections, ...
    public func fetchLibraryViews(userId: String) async throws -> [MediaFolder] {
        let request = try makeRequest(path: "/emby/Users/\(userId)/Views")
        return try await sendAndDecode(ItemsResponse<MediaFolder>.self, request: request).items
    }

    /// `GET /emby/Users/{userId}/Items/Resume` — partially watched movies & episodes.
    public func fetchContinueWatching(userId: String, limit: Int = 20) async throws -> [BaseItemDto] {
        let request = try makeRequest(
            path: "/emby/Users/\(userId)/Items/Resume",
            queryItems: [
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "Recursive", value: "true"),
                URLQueryItem(name: "Fields", value: Self.vodListFields),
                URLQueryItem(name: "MediaTypes", value: "Video")
            ]
        )
        return try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request).items
    }

    /// `GET /emby/Shows/NextUp` — the next unwatched episode of series the user is following.
    public func fetchNextUp(userId: String, limit: Int = 20) async throws -> [BaseItemDto] {
        let request = try makeRequest(
            path: "/emby/Shows/NextUp",
            queryItems: [
                URLQueryItem(name: "UserId", value: userId),
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "Fields", value: Self.vodListFields)
            ]
        )
        return try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request).items
    }

    /// `GET /emby/Users/{userId}/Items` — recursive library query (e.g. `Movie`, `Series`), optionally searched.
    public func fetchLibraryItems(
        userId: String,
        parentId: String? = nil,
        includeItemTypes: [String] = ["Movie", "Series"],
        searchTerm: String? = nil,
        limit: Int = 40,
        sortBy: String = "DateCreated,SortName",
        sortOrder: String = "Descending"
    ) async throws -> [BaseItemDto] {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "IncludeItemTypes", value: includeItemTypes.joined(separator: ",")),
            URLQueryItem(name: "SortBy", value: sortBy),
            URLQueryItem(name: "SortOrder", value: sortOrder),
            URLQueryItem(name: "Fields", value: Self.vodListFields)
        ]
        if let parentId, !parentId.isEmpty {
            queryItems.append(URLQueryItem(name: "ParentId", value: parentId))
        }
        if let term = searchTerm?.trimmingCharacters(in: .whitespacesAndNewlines), !term.isEmpty {
            queryItems.append(URLQueryItem(name: "SearchTerm", value: term))
        }
        let request = try makeRequest(path: "/emby/Users/\(userId)/Items", queryItems: queryItems)
        return try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request).items
    }

    /// `GET /emby/Shows/{seriesId}/Seasons`
    public func fetchSeasons(seriesId: String, userId: String) async throws -> [BaseItemDto] {
        let request = try makeRequest(
            path: "/emby/Shows/\(seriesId)/Seasons",
            queryItems: [
                URLQueryItem(name: "UserId", value: userId),
                URLQueryItem(name: "Fields", value: "Overview,PrimaryImageAspectRatio")
            ]
        )
        return try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request).items
    }

    /// `GET /emby/Shows/{seriesId}/Episodes` (all seasons, or one `seasonId`).
    public func fetchEpisodes(seriesId: String, seasonId: String? = nil, userId: String) async throws -> [BaseItemDto] {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "UserId", value: userId),
            URLQueryItem(name: "Fields", value: "Overview,PrimaryImageAspectRatio"),
            URLQueryItem(name: "Limit", value: "500")
        ]
        if let seasonId, !seasonId.isEmpty {
            queryItems.append(URLQueryItem(name: "SeasonId", value: seasonId))
        }
        let request = try makeRequest(path: "/emby/Shows/\(seriesId)/Episodes", queryItems: queryItems)
        return try await sendAndDecode(ItemsResponse<BaseItemDto>.self, request: request).items
    }

    /// `GET /emby/Users/{userId}/Items/{itemId}` — full detail incl. `MediaSources`, genres and taglines.
    public func fetchItemDetail(itemId: String, userId: String) async throws -> BaseItemDto {
        let request = try makeRequest(path: "/emby/Users/\(userId)/Items/\(itemId)")
        return try await sendAndDecode(BaseItemDto.self, request: request)
    }

    // MARK: Artwork

    /// Artwork URL for any item. Emby serves images without credentials, so no `api_key` is attached
    /// (these URLs are safe for the Top Shelf App Group snapshot).
    public func imageURL(itemId: String, type: VODImageType = .primary, tag: String? = nil, maxWidth: Int = 600) -> URL? {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90")
        ]
        if let tag, !tag.isEmpty {
            queryItems.append(URLQueryItem(name: "tag", value: tag))
        }
        return buildURL(path: "/emby/Items/\(itemId)/Images/\(type.rawValue)", queryItems: queryItems)
    }

    /// Best artwork for an item at the requested shape, falling back through Thumb / Backdrop / parent artwork / Primary.
    public func artworkURL(for item: BaseItemDto, style: VODArtworkStyle, maxWidth: Int = 600) -> URL? {
        let tags = item.imageTags ?? [:]
        let primary = tags["Primary"]
        let ownBackdrop = item.backdropImageTags?.first
        let parentBackdrop: (id: String, tag: String)? = {
            guard let id = item.parentBackdropItemId ?? item.seriesId, let tag = item.parentBackdropImageTags?.first else { return nil }
            return (id, tag)
        }()

        func make(_ id: String, _ type: VODImageType, _ tag: String?) -> URL? {
            imageURL(itemId: id, type: type, tag: tag, maxWidth: maxWidth)
        }

        switch style {
        case .poster:
            if let primary { return make(item.id, .primary, primary) }
            if item.isEpisode, let seriesId = item.seriesId, let tag = item.seriesPrimaryImageTag {
                return make(seriesId, .primary, tag)
            }
        case .landscape:
            if item.isEpisode {
                // Episode stills are landscape; square/portrait stills read better as the show's backdrop.
                if let primary, (item.primaryImageAspectRatio ?? 1.78) >= 1.3 { return make(item.id, .primary, primary) }
                if let parentBackdrop { return make(parentBackdrop.id, .backdrop, parentBackdrop.tag) }
                if let primary { return make(item.id, .primary, primary) }
            }
            if let thumb = tags["Thumb"] { return make(item.id, .thumb, thumb) }
            if let ownBackdrop { return make(item.id, .backdrop, ownBackdrop) }
            if let parentBackdrop { return make(parentBackdrop.id, .backdrop, parentBackdrop.tag) }
        case .backdrop:
            if let ownBackdrop { return make(item.id, .backdrop, ownBackdrop) }
            if let parentBackdrop { return make(parentBackdrop.id, .backdrop, parentBackdrop.tag) }
            if let thumb = tags["Thumb"] { return make(item.id, .thumb, thumb) }
        }
        if let primary { return make(item.id, .primary, primary) }
        if item.isEpisode, let seriesId = item.seriesId, let tag = item.seriesPrimaryImageTag {
            return make(seriesId, .primary, tag)
        }
        return nil
    }

    // MARK: Playback resolution

    /// Asks Emby for the item's media source and returns a URL `AVPlayer` can play, with `api_key` attached.
    ///
    /// H.264/HEVC + AAC/AC3/E-AC3/MP3 in mp4/m4v/mov streams as the original file; everything else (mkv, DTS, ...) goes
    /// through Emby HLS (`master.m3u8`). `PlaybackInfo` does not touch watch history.
    public func resolveVODStream(itemId: String, userId: String, resumePositionTicks: Int64 = 0) async throws -> VODStream {
        guard let token = session?.accessToken else { throw EmbyClientError.unauthenticated }
        var request = try makeRequest(
            path: "/emby/Items/\(itemId)/PlaybackInfo",
            method: "POST",
            queryItems: [
                URLQueryItem(name: "UserId", value: userId),
                URLQueryItem(name: "StartTimeTicks", value: String(max(0, resumePositionTicks))),
                URLQueryItem(name: "IsPlayback", value: "false"),
                URLQueryItem(name: "AutoOpenLiveStream", value: "false")
            ]
        )
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let info = try await sendAndDecode(VODPlaybackInfoResponse.self, request: request)
        guard let source = info.mediaSources.first else { throw EmbyClientError.invalidResponse }

        let method = Self.playMethod(for: source)
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "MediaSourceId", value: source.id),
            URLQueryItem(name: "DeviceId", value: connection.deviceId)
        ]
        if let playSessionId = info.playSessionId {
            queryItems.append(URLQueryItem(name: "PlaySessionId", value: playSessionId))
        }
        let path: String
        switch method {
        case .directStream, .directPlay:
            path = "/emby/Videos/\(itemId)/stream.\((source.container ?? "mp4").lowercased())"
            queryItems.append(URLQueryItem(name: "Static", value: "true"))
        case .transcode:
            path = "/emby/Videos/\(itemId)/master.m3u8"
            queryItems.append(contentsOf: [
                URLQueryItem(name: "VideoCodec", value: "h264,hevc"),
                URLQueryItem(name: "AudioCodec", value: "aac,ac3,eac3"),
                URLQueryItem(name: "SegmentContainer", value: "ts")
            ])
        }
        queryItems.append(URLQueryItem(name: "api_key", value: token))
        guard let url = buildURL(path: path, queryItems: queryItems) else { throw EmbyClientError.invalidURL(path) }
        return VODStream(itemId: itemId, url: url, mediaSourceId: source.id, playSessionId: info.playSessionId,
                         playMethod: method, resumePositionTicks: max(0, resumePositionTicks))
    }

    static func playMethod(for source: MediaSourceDto) -> VODPlayMethod {
        let nativeContainers: Set<String> = ["mp4", "m4v", "mov"]
        let nativeVideo: Set<String> = ["h264", "hevc", "h265"]
        let nativeAudio: Set<String> = ["aac", "ac3", "eac3", "mp3", "alac"]
        guard let container = source.container?.lowercased(), nativeContainers.contains(container),
              source.supportsDirectStream != false,
              let video = source.videoCodec, nativeVideo.contains(video) else { return .transcode }
        let audio = source.audioCodecs
        return audio.isEmpty || audio.contains(where: nativeAudio.contains) ? .directStream : .transcode
    }

    // MARK: Playback reporting

    /// `POST /emby/Sessions/Playing`
    public func reportPlaybackStart(_ report: PlaybackReport) async throws {
        try await postPlaybackReport(path: "/emby/Sessions/Playing", report: report)
    }

    /// `POST /emby/Sessions/Playing/Progress`
    public func reportPlaybackProgress(_ report: PlaybackReport) async throws {
        try await postPlaybackReport(path: "/emby/Sessions/Playing/Progress", report: report)
    }

    /// `POST /emby/Sessions/Playing/Stopped` — saves the resume position.
    public func reportPlaybackStopped(_ report: PlaybackReport) async throws {
        try await postPlaybackReport(path: "/emby/Sessions/Playing/Stopped", report: report)
    }

    private func postPlaybackReport(path: String, report: PlaybackReport) async throws {
        var request = try makeRequest(path: path, method: "POST")
        request.httpBody = try JSONSerialization.data(withJSONObject: report.jsonObject, options: [.sortedKeys])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw EmbyClientError.httpStatus(response.statusCode, String(data: response.data, encoding: .utf8))
        }
    }

    // MARK: Top Shelf

    /// Continue Watching cards for the Top Shelf snapshot (credential-free landscape artwork).
    public func topShelfMediaItems(from items: [BaseItemDto], limit: Int = 10) -> [TopShelfMediaItem] {
        items.prefix(limit).map { item in
            TopShelfMediaItem(item: item, artworkURL: artworkURL(for: item, style: .landscape, maxWidth: 800))
        }
    }
}
