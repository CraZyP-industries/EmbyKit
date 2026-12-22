import Foundation

/// Generic paginated response wrapper used across Emby 4.10 endpoints.
public struct ItemsResponse<Item: Codable & Sendable>: Codable, Sendable {
    public let items: [Item]
    public let totalRecordCount: Int

    public init(items: [Item], totalRecordCount: Int) {
        self.items = items
        self.totalRecordCount = totalRecordCount
    }

    enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        self.totalRecordCount = try container.decodeIfPresent(Int.self, forKey: .totalRecordCount) ?? self.items.count
    }
}

/// Public server information returned by `GET /emby/System/Info/Public`.
public struct PublicSystemInfo: Codable, Sendable, Equatable {
    public let id: String
    public let serverName: String
    public let version: String
    public let localAddress: String?
    public let wanAddress: String?
    /// Jellyfin reports "Jellyfin Server"; Emby (4.8 and older at least) omits it.
    public let productName: String?

    public init(
        id: String,
        serverName: String,
        version: String,
        localAddress: String? = nil,
        wanAddress: String? = nil,
        productName: String? = nil
    ) {
        self.id = id
        self.serverName = serverName
        self.version = version
        self.localAddress = localAddress
        self.wanAddress = wanAddress
        self.productName = productName
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case serverName = "ServerName"
        case version = "Version"
        case localAddress = "LocalAddress"
        case wanAddress = "WanAddress"
        case productName = "ProductName"
    }
}

/// User metadata returned inside `AuthenticationResult`.
public struct EmbyUser: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let serverId: String?
    public let hasPassword: Bool?

    public init(
        id: String,
        name: String,
        serverId: String? = nil,
        hasPassword: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.serverId = serverId
        self.hasPassword = hasPassword
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case serverId = "ServerId"
        case hasPassword = "HasPassword"
    }
}

/// Response returned by `POST /emby/Users/AuthenticateByName`.
public struct AuthenticationResult: Codable, Sendable, Equatable {
    public let user: EmbyUser
    public let accessToken: String
    public let serverId: String?

    public init(user: EmbyUser, accessToken: String, serverId: String? = nil) {
        self.user = user
        self.accessToken = accessToken
        self.serverId = serverId
    }

    public var asSession: AuthSession {
        AuthSession(
            accessToken: accessToken,
            userId: user.id,
            username: user.name,
            serverId: serverId ?? user.serverId
        )
    }

    enum CodingKeys: String, CodingKey {
        case user = "User"
        case accessToken = "AccessToken"
        case serverId = "ServerId"
    }
}

/// Top-level user library view (Movies, TV Shows, Live TV, etc.).
public struct MediaFolder: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let collectionType: String?
    public let imageTags: [String: String]?

    public init(
        id: String,
        name: String,
        collectionType: String? = nil,
        imageTags: [String: String]? = nil
    ) {
        self.id = id
        self.name = name
        self.collectionType = collectionType
        self.imageTags = imageTags
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case collectionType = "CollectionType"
        case imageTags = "ImageTags"
    }
}

/// Playback progress metadata attached to a `BaseItemDto`.
public struct UserItemDataDto: Codable, Sendable, Equatable, Hashable {
    public let playbackPositionTicks: Int64?
    public let playCount: Int?
    public let isFavorite: Bool?
    public let played: Bool?
    public let playedPercentage: Double?

    public init(
        playbackPositionTicks: Int64? = nil,
        playCount: Int? = nil,
        isFavorite: Bool? = nil,
        played: Bool? = nil,
        playedPercentage: Double? = nil
    ) {
        self.playbackPositionTicks = playbackPositionTicks
        self.playCount = playCount
        self.isFavorite = isFavorite
        self.played = played
        self.playedPercentage = playedPercentage
    }

    enum CodingKeys: String, CodingKey {
        case playbackPositionTicks = "PlaybackPositionTicks"
        case playCount = "PlayCount"
        case isFavorite = "IsFavorite"
        case played = "Played"
        case playedPercentage = "PlayedPercentage"
    }
}

/// One audio / video / subtitle stream of a media source (`MediaSources[].MediaStreams[]`).
public struct MediaStreamDto: Codable, Sendable, Equatable, Hashable {
    public let index: Int?
    public let type: String?
    public let codec: String?
    public let language: String?
    public let displayTitle: String?
    public let width: Int?
    public let height: Int?
    public let aspectRatio: String?
    public let isInterlaced: Bool?

    public init(index: Int? = nil, type: String? = nil, codec: String? = nil, language: String? = nil,
                displayTitle: String? = nil, width: Int? = nil, height: Int? = nil,
                aspectRatio: String? = nil, isInterlaced: Bool? = nil) {
        self.index = index
        self.type = type
        self.codec = codec
        self.language = language
        self.displayTitle = displayTitle
        self.width = width
        self.height = height
        self.aspectRatio = aspectRatio
        self.isInterlaced = isInterlaced
    }

    /// Parsed numeric aspect ratio from `aspectRatio` (e.g. "4:3" -> 1.333, "16:9" -> 1.778),
    /// falling back to `width / height` when available.
    public var parsedAspectRatio: Double? {
        if let raw = aspectRatio?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let parts = raw.split(separator: ":")
            if parts.count == 2,
               let w = Double(parts[0].trimmingCharacters(in: .whitespaces)),
               let h = Double(parts[1].trimmingCharacters(in: .whitespaces)),
               w > 0, h > 0 {
                return w / h
            }
            if let numeric = Double(raw), numeric > 0 {
                return numeric
            }
        }
        if let w = width, let h = height, w > 0, h > 0 {
            return Double(w) / Double(h)
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case index = "Index"
        case type = "Type"
        case codec = "Codec"
        case language = "Language"
        case displayTitle = "DisplayTitle"
        case width = "Width"
        case height = "Height"
        case aspectRatio = "AspectRatio"
        case isInterlaced = "IsInterlaced"
    }
}

/// A playable file / version of a VOD item (`MediaSources[]` on item detail and `PlaybackInfo`).
public struct MediaSourceDto: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let container: String?
    public let name: String?
    public let supportsDirectPlay: Bool?
    public let supportsDirectStream: Bool?
    public let supportsTranscoding: Bool?
    public let runTimeTicks: Int64?
    public let bitrate: Int?
    public let mediaStreams: [MediaStreamDto]?

    public init(
        id: String,
        container: String? = nil,
        name: String? = nil,
        supportsDirectPlay: Bool? = nil,
        supportsDirectStream: Bool? = nil,
        supportsTranscoding: Bool? = nil,
        runTimeTicks: Int64? = nil,
        bitrate: Int? = nil,
        mediaStreams: [MediaStreamDto]? = nil
    ) {
        self.id = id
        self.container = container
        self.name = name
        self.supportsDirectPlay = supportsDirectPlay
        self.supportsDirectStream = supportsDirectStream
        self.supportsTranscoding = supportsTranscoding
        self.runTimeTicks = runTimeTicks
        self.bitrate = bitrate
        self.mediaStreams = mediaStreams
    }

    public var primaryVideoStream: MediaStreamDto? { mediaStreams?.first { $0.type == "Video" } }
    public var videoCodec: String? { primaryVideoStream?.codec?.lowercased() }
    public var audioCodecs: [String] { (mediaStreams ?? []).filter { $0.type == "Audio" }.compactMap { $0.codec?.lowercased() } }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case container = "Container"
        case name = "Name"
        case supportsDirectPlay = "SupportsDirectPlay"
        case supportsDirectStream = "SupportsDirectStream"
        case supportsTranscoding = "SupportsTranscoding"
        case runTimeTicks = "RunTimeTicks"
        case bitrate = "Bitrate"
        case mediaStreams = "MediaStreams"
    }
}

/// Core VOD media item (Movie, Series, Season, Episode, Recording).
public struct BaseItemDto: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let type: String
    public let overview: String?
    public let seriesName: String?
    public let parentIndexNumber: Int?
    public let indexNumber: Int?
    public let productionYear: Int?
    public let runTimeTicks: Int64?
    public let imageTags: [String: String]?
    public let userData: UserItemDataDto?

    // Emby 4.10 VOD fields (all optional so older payloads and fixtures keep decoding).
    public let seriesId: String?
    public let seasonId: String?
    public let seasonName: String?
    public let officialRating: String?
    public let communityRating: Double?
    public let genres: [String]?
    public let taglines: [String]?
    public let primaryImageAspectRatio: Double?
    public let backdropImageTags: [String]?
    public let parentBackdropItemId: String?
    public let parentBackdropImageTags: [String]?
    public let seriesPrimaryImageTag: String?
    public let isFolder: Bool?
    public let childCount: Int?
    public let mediaType: String?
    public let mediaSources: [MediaSourceDto]?

    public init(
        id: String,
        name: String,
        type: String,
        overview: String? = nil,
        seriesName: String? = nil,
        parentIndexNumber: Int? = nil,
        indexNumber: Int? = nil,
        productionYear: Int? = nil,
        runTimeTicks: Int64? = nil,
        imageTags: [String: String]? = nil,
        userData: UserItemDataDto? = nil,
        seriesId: String? = nil,
        seasonId: String? = nil,
        seasonName: String? = nil,
        officialRating: String? = nil,
        communityRating: Double? = nil,
        genres: [String]? = nil,
        taglines: [String]? = nil,
        primaryImageAspectRatio: Double? = nil,
        backdropImageTags: [String]? = nil,
        parentBackdropItemId: String? = nil,
        parentBackdropImageTags: [String]? = nil,
        seriesPrimaryImageTag: String? = nil,
        isFolder: Bool? = nil,
        childCount: Int? = nil,
        mediaType: String? = nil,
        mediaSources: [MediaSourceDto]? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.overview = overview
        self.seriesName = seriesName
        self.parentIndexNumber = parentIndexNumber
        self.indexNumber = indexNumber
        self.productionYear = productionYear
        self.runTimeTicks = runTimeTicks
        self.imageTags = imageTags
        self.userData = userData
        self.seriesId = seriesId
        self.seasonId = seasonId
        self.seasonName = seasonName
        self.officialRating = officialRating
        self.communityRating = communityRating
        self.genres = genres
        self.taglines = taglines
        self.primaryImageAspectRatio = primaryImageAspectRatio
        self.backdropImageTags = backdropImageTags
        self.parentBackdropItemId = parentBackdropItemId
        self.parentBackdropImageTags = parentBackdropImageTags
        self.seriesPrimaryImageTag = seriesPrimaryImageTag
        self.isFolder = isFolder
        self.childCount = childCount
        self.mediaType = mediaType
        self.mediaSources = mediaSources
    }

    /// Runtime in seconds (Emby ticks are 10,000,000 per second).
    public var runtimeSeconds: TimeInterval? {
        guard let runTimeTicks else { return nil }
        return TimeInterval(runTimeTicks) / 10_000_000.0
    }

    public var isSeries: Bool { type == "Series" }
    public var isMovie: Bool { type == "Movie" }
    public var isEpisode: Bool { type == "Episode" }

    /// Saved resume position in seconds (0 when none).
    public var resumePositionSeconds: TimeInterval {
        guard let ticks = userData?.playbackPositionTicks, ticks > 0 else { return 0 }
        return TimeInterval(ticks) / 10_000_000.0
    }

    /// Resume progress from 0.0 to 1.0 when available.
    public var resumeProgress: Double {
        if let pct = userData?.playedPercentage {
            return min(max(pct / 100.0, 0.0), 1.0)
        }
        guard let pos = userData?.playbackPositionTicks,
              let total = runTimeTicks,
              total > 0 else {
            return 0.0
        }
        return min(max(Double(pos) / Double(total), 0.0), 1.0)
    }

    /// `S2E4` style label for episodes.
    public var episodeCode: String? {
        guard let season = parentIndexNumber, let episode = indexNumber else { return nil }
        return "S\(season)E\(episode)"
    }

    /// `1h 53m` / `22m` runtime label.
    public var runtimeLabel: String? {
        guard let seconds = runtimeSeconds, seconds > 0 else { return nil }
        let minutes = max(1, Int((seconds / 60).rounded()))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case type = "Type"
        case overview = "Overview"
        case seriesName = "SeriesName"
        case parentIndexNumber = "ParentIndexNumber"
        case indexNumber = "IndexNumber"
        case productionYear = "ProductionYear"
        case runTimeTicks = "RunTimeTicks"
        case imageTags = "ImageTags"
        case userData = "UserData"
        case seriesId = "SeriesId"
        case seasonId = "SeasonId"
        case seasonName = "SeasonName"
        case officialRating = "OfficialRating"
        case communityRating = "CommunityRating"
        case genres = "Genres"
        case taglines = "Taglines"
        case primaryImageAspectRatio = "PrimaryImageAspectRatio"
        case backdropImageTags = "BackdropImageTags"
        case parentBackdropItemId = "ParentBackdropItemId"
        case parentBackdropImageTags = "ParentBackdropImageTags"
        case seriesPrimaryImageTag = "SeriesPrimaryImageTag"
        case isFolder = "IsFolder"
        case childCount = "ChildCount"
        case mediaType = "MediaType"
        case mediaSources = "MediaSources"
    }
}

/// Standard Emby Live TV channel returned by `GET /emby/LiveTv/Channels`.
public struct LiveTVChannel: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let number: String?
    public let channelType: String?
    public let imageTags: [String: String]?
    public let currentProgram: LiveTVProgram?

    public init(
        id: String,
        name: String,
        number: String? = nil,
        channelType: String? = nil,
        imageTags: [String: String]? = nil,
        currentProgram: LiveTVProgram? = nil
    ) {
        self.id = id
        self.name = name
        self.number = number
        self.channelType = channelType
        self.imageTags = imageTags
        self.currentProgram = currentProgram
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case number = "Number"
        case channelType = "ChannelType"
        case imageTags = "ImageTags"
        case currentProgram = "CurrentProgram"
    }
}

/// Standard Emby Live TV EPG program returned by `GET /emby/LiveTv/Programs`.
///
/// Emby 4.10.3 omits most flags (`IsLive`, `IsSports`, ...) when they are false, and only
/// includes `Overview`/`Genres` when requested through `Fields`, so every non-identity field is optional.
public struct LiveTVProgram: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let channelId: String?
    public let name: String
    public let episodeTitle: String?
    public let overview: String?
    public let startDate: Date?
    public let endDate: Date?
    public let isLive: Bool?
    public let isPremiere: Bool?
    public let isRepeat: Bool?
    public let isSeries: Bool?
    public let isSports: Bool?
    public let isNews: Bool?
    public let isMovie: Bool?
    public let runTimeTicks: Int64?
    public let genres: [String]?

    public init(
        id: String,
        channelId: String? = nil,
        name: String,
        episodeTitle: String? = nil,
        overview: String? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        isLive: Bool? = nil,
        isSports: Bool? = nil,
        isNews: Bool? = nil,
        isPremiere: Bool? = nil,
        isRepeat: Bool? = nil,
        isSeries: Bool? = nil,
        isMovie: Bool? = nil,
        runTimeTicks: Int64? = nil,
        genres: [String]? = nil
    ) {
        self.id = id
        self.channelId = channelId
        self.name = name
        self.episodeTitle = episodeTitle
        self.overview = overview
        self.startDate = startDate
        self.endDate = endDate
        self.isLive = isLive
        self.isPremiere = isPremiere
        self.isRepeat = isRepeat
        self.isSeries = isSeries
        self.isSports = isSports
        self.isNews = isNews
        self.isMovie = isMovie
        self.runTimeTicks = runTimeTicks
        self.genres = genres
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case channelId = "ChannelId"
        case name = "Name"
        case episodeTitle = "EpisodeTitle"
        case overview = "Overview"
        case startDate = "StartDate"
        case endDate = "EndDate"
        case isLive = "IsLive"
        case isPremiere = "IsPremiere"
        case isRepeat = "IsRepeat"
        case isSeries = "IsSeries"
        case isSports = "IsSports"
        case isNews = "IsNews"
        case isMovie = "IsMovie"
        case runTimeTicks = "RunTimeTicks"
        case genres = "Genres"
    }
}
