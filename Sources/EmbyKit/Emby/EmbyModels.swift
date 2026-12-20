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

    public init(
        id: String,
        serverName: String,
        version: String,
        localAddress: String? = nil,
        wanAddress: String? = nil
    ) {
        self.id = id
        self.serverName = serverName
        self.version = version
        self.localAddress = localAddress
        self.wanAddress = wanAddress
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case serverName = "ServerName"
        case version = "Version"
        case localAddress = "LocalAddress"
        case wanAddress = "WanAddress"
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
public struct UserItemDataDto: Codable, Sendable, Equatable {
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

/// Core VOD media item (Movie, Episode, Series, Recording).
public struct BaseItemDto: Codable, Sendable, Equatable, Identifiable {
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
        userData: UserItemDataDto? = nil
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
    }

    /// Runtime in seconds (Emby ticks are 10,000,000 per second).
    public var runtimeSeconds: TimeInterval? {
        guard let runTimeTicks else { return nil }
        return TimeInterval(runTimeTicks) / 10_000_000.0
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
