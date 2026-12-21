import Foundation

/// Capabilities advertised by `GET /emby/RightBack/Capabilities`.
public struct RightBackCapabilities: Codable, Sendable, Equatable {
    public let pluginName: String
    public let pluginId: String?
    public let pluginVersion: String
    public let apiVersion: Int
    public let chapterPrefix: String?
    public let features: [String: Bool]
    public let endpoints: [String: String]
    public let fillerClipCount: Int?

    public init(
        pluginName: String,
        pluginId: String? = nil,
        pluginVersion: String,
        apiVersion: Int,
        chapterPrefix: String? = nil,
        features: [String: Bool] = [:],
        endpoints: [String: String] = [:],
        fillerClipCount: Int? = nil
    ) {
        self.pluginName = pluginName
        self.pluginId = pluginId
        self.pluginVersion = pluginVersion
        self.apiVersion = apiVersion
        self.chapterPrefix = chapterPrefix
        self.features = features
        self.endpoints = endpoints
        self.fillerClipCount = fillerClipCount
    }

    enum CodingKeys: String, CodingKey {
        case pluginName = "PluginName"
        case pluginId = "PluginId"
        case pluginVersion = "PluginVersion"
        case apiVersion = "ApiVersion"
        case chapterPrefix = "ChapterPrefix"
        case features = "Features"
        case endpoints = "Endpoints"
        case fillerClipCount = "FillerClipCount"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.pluginName = try c.decode(String.self, forKey: .pluginName)
        self.pluginId = try c.decodeIfPresent(String.self, forKey: .pluginId)
        self.pluginVersion = try c.decode(String.self, forKey: .pluginVersion)
        self.apiVersion = try c.decodeIfPresent(Int.self, forKey: .apiVersion) ?? 1
        self.chapterPrefix = try c.decodeIfPresent(String.self, forKey: .chapterPrefix)
        self.features = try c.decodeIfPresent([String: Bool].self, forKey: .features) ?? [:]
        self.endpoints = try c.decodeIfPresent([String: String].self, forKey: .endpoints) ?? [:]
        self.fillerClipCount = try c.decodeIfPresent(Int.self, forKey: .fillerClipCount)
    }
}

/// Response from `GET /emby/RightBack/LiveTv/Proxy/Catalog`.
public struct ProxyCatalogResponse: Codable, Sendable, Equatable {
    public let totalSources: Int
    public let enabledCount: Int
    public let catalog: [ProxyCatalogSource]

    public init(totalSources: Int, enabledCount: Int, catalog: [ProxyCatalogSource]) {
        self.totalSources = totalSources
        self.enabledCount = enabledCount
        self.catalog = catalog
    }

    enum CodingKeys: String, CodingKey {
        case totalSources = "TotalSources"
        case enabledCount = "EnabledCount"
        case catalog = "Catalog"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.catalog = try c.decodeIfPresent([ProxyCatalogSource].self, forKey: .catalog) ?? []
        self.totalSources = try c.decodeIfPresent(Int.self, forKey: .totalSources) ?? self.catalog.count
        self.enabledCount = try c.decodeIfPresent(Int.self, forKey: .enabledCount) ?? 0
    }
}

/// A selectable FAST/IPTV proxy source entry from WBRB v1.1.0.
public struct ProxyCatalogSource: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let caveat: String?
    public let reservePreset: String?
    public let offset: Int
    public let channelBand: String?
    public let shiftAll: Bool
    public let sourceUrl: String
    public let epgUrl: String?
    public let enabledInCatalog: Bool
    public let hasCustomOverride: Bool
    public let effectivelyEnabled: Bool
    public let proxyPath: String

    public init(
        id: String,
        name: String,
        description: String? = nil,
        caveat: String? = nil,
        reservePreset: String? = nil,
        offset: Int = 0,
        channelBand: String? = nil,
        shiftAll: Bool = false,
        sourceUrl: String,
        epgUrl: String? = nil,
        enabledInCatalog: Bool = true,
        hasCustomOverride: Bool = false,
        effectivelyEnabled: Bool = true,
        proxyPath: String
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.caveat = caveat
        self.reservePreset = reservePreset
        self.offset = offset
        self.channelBand = channelBand
        self.shiftAll = shiftAll
        self.sourceUrl = sourceUrl
        self.epgUrl = epgUrl
        self.enabledInCatalog = enabledInCatalog
        self.hasCustomOverride = hasCustomOverride
        self.effectivelyEnabled = effectivelyEnabled
        self.proxyPath = proxyPath
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case description = "Description"
        case caveat = "Caveat"
        case reservePreset = "ReservePreset"
        case offset = "Offset"
        case channelBand = "ChannelBand"
        case shiftAll = "ShiftAll"
        case sourceUrl = "SourceUrl"
        case epgUrl = "EpgUrl"
        case enabledInCatalog = "EnabledInCatalog"
        case hasCustomOverride = "HasCustomOverride"
        case effectivelyEnabled = "EffectivelyEnabled"
        case proxyPath = "ProxyPath"
    }
}

/// Channel tier tag returned by `GET /emby/RightBack/Client/Lineup`.
public enum ChannelTier: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    /// Home-market broadcast locals (WCBS 2, WNBC 4, ...).
    case local
    /// WBRB v1.2.0 Classic Cable presets (MTV, Nickelodeon, TNT, ...).
    case cable
    /// User-defined WBRB virtual channels (101/102 and friends).
    case custom
    /// FAST / IPTV proxy channels.
    case fast

    /// Legacy name for the custom WBRB virtual tier (WBRB <= v1.1.0 labelled these channels "wbrb").
    public static let wbrb: ChannelTier = .custom

    /// Tolerant decoding: "local" -> .local, "cable" -> .cable, "custom" or legacy "wbrb" -> .custom, and "fast" or any
    /// unknown tier -> .fast so a new server tier never makes the whole lineup fail to decode.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ChannelTier.parse(raw) ?? .fast
    }

    /// Parses a WBRB tier label or deep-link alias; nil when unrecognised.
    /// Accepts `local`/`locals`, `cable`, `custom`/`wbrb`/`virtual`, and `fast`.
    public static func parse(_ raw: String) -> ChannelTier? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "local", "locals": return .local
        case "cable": return .cable
        case "custom", "wbrb", "virtual": return .custom
        case "fast": return .fast
        default: return nil
        }
    }

    /// Tiers the WBRB server marks as first-class WBRB-managed channels (everything except FAST proxy channels).
    public var isWBRBManaged: Bool { self != .fast }

    public var displayName: String {
        switch self {
        case .local: return "Locals"
        case .cable: return "Cable"
        case .custom: return "Custom"
        case .fast: return "FAST"
        }
    }
}

/// Stream health status reported by WBRB health checks.
public enum StreamHealthStatus: String, Codable, Sendable, Equatable {
    case online = "Online"
    case offline = "Offline"
    case unknown = "Unknown"
}

/// Response from `GET /emby/RightBack/Client/Lineup`.
public struct ClientLineupResponse: Codable, Sendable, Equatable {
    public let generatedUtc: Date
    public let totalChannels: Int
    public let virtualChannels: Int
    public let proxyChannels: Int
    public let duplicatesRemoved: Int
    public let offlineExcluded: Int
    public let truncatedByMaxChannels: Bool
    public let channels: [LineupChannel]

    public init(
        generatedUtc: Date,
        totalChannels: Int,
        virtualChannels: Int,
        proxyChannels: Int,
        duplicatesRemoved: Int,
        offlineExcluded: Int,
        truncatedByMaxChannels: Bool,
        channels: [LineupChannel]
    ) {
        self.generatedUtc = generatedUtc
        self.totalChannels = totalChannels
        self.virtualChannels = virtualChannels
        self.proxyChannels = proxyChannels
        self.duplicatesRemoved = duplicatesRemoved
        self.offlineExcluded = offlineExcluded
        self.truncatedByMaxChannels = truncatedByMaxChannels
        self.channels = channels
    }

    enum CodingKeys: String, CodingKey {
        case generatedUtc = "GeneratedUtc"
        case totalChannels = "TotalChannels"
        case virtualChannels = "VirtualChannels"
        case proxyChannels = "ProxyChannels"
        case duplicatesRemoved = "DuplicatesRemoved"
        case offlineExcluded = "OfflineExcluded"
        case truncatedByMaxChannels = "TruncatedByMaxChannels"
        case channels = "Channels"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.generatedUtc = try c.decode(Date.self, forKey: .generatedUtc)
        self.channels = try c.decodeIfPresent([LineupChannel].self, forKey: .channels) ?? []
        self.totalChannels = try c.decodeIfPresent(Int.self, forKey: .totalChannels) ?? self.channels.count
        self.virtualChannels = try c.decodeIfPresent(Int.self, forKey: .virtualChannels) ?? 0
        self.proxyChannels = try c.decodeIfPresent(Int.self, forKey: .proxyChannels) ?? 0
        self.duplicatesRemoved = try c.decodeIfPresent(Int.self, forKey: .duplicatesRemoved) ?? 0
        self.offlineExcluded = try c.decodeIfPresent(Int.self, forKey: .offlineExcluded) ?? 0
        self.truncatedByMaxChannels = try c.decodeIfPresent(Bool.self, forKey: .truncatedByMaxChannels) ?? false
    }
}

/// Program metadata embedded inside `LineupChannel`.
public struct LineupProgram: Codable, Sendable, Equatable {
    public let title: String
    public let subTitle: String?
    public let description: String?
    public let startUtc: Date
    public let endUtc: Date
    public let iconUrl: String?
    public let progressPercent: Double

    public init(
        title: String,
        subTitle: String? = nil,
        description: String? = nil,
        startUtc: Date,
        endUtc: Date,
        iconUrl: String? = nil,
        progressPercent: Double = 0
    ) {
        self.title = title
        self.subTitle = subTitle
        self.description = description
        self.startUtc = startUtc
        self.endUtc = endUtc
        self.iconUrl = iconUrl
        self.progressPercent = progressPercent
    }

    enum CodingKeys: String, CodingKey {
        case title = "Title"
        case subTitle = "SubTitle"
        case description = "Description"
        case startUtc = "StartUtc"
        case endUtc = "EndUtc"
        case iconUrl = "IconUrl"
        case progressPercent = "ProgressPercent"
    }
}

/// Unified channel entry returned by `GET /emby/RightBack/Client/Lineup`.
public struct LineupChannel: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sourceId ?? tier.rawValue)-\(number)" }

    /// true when the server advertised a WBRB v1.2.0 CRT-profile stream for this channel.
    public var advertisesCrtStream: Bool {
        let path = crtStreamPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let url = crtStreamUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !path.isEmpty || !url.isEmpty
    }

    /// true when the server advertised a WBRB v1.1.1 native HLS endpoint for this channel.
    public var advertisesDirectHLS: Bool {
        let path = hlsPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let url = hlsUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !path.isEmpty || !url.isEmpty
    }

    public let number: String
    public let name: String
    public let group: String?
    public let tier: ChannelTier
    public let sourceId: String?
    public let sourceName: String?
    public let logoUrl: String?
    public let streamUrl: String
    /// WBRB v1.1.1 native HLS playlist path relative to the Emby API root, e.g. /RightBack/LiveTv/hls/wcbs-2/live.m3u8
    /// (no /emby prefix). nil for FAST/proxy channels and older WBRB servers.
    public let hlsPath: String?
    /// WBRB v1.1.1 absolute native HLS playlist URL, e.g. http://host:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8
    public let hlsUrl: String?
    /// WBRB v1.2.0 CRT-profile stream path relative to the Emby API root (no /emby prefix), e.g.
    /// /RightBack/LiveTv/stream/wcbs-2?profile=crt. nil for FAST/proxy channels and older WBRB servers.
    public let crtStreamPath: String?
    /// WBRB v1.2.0 absolute CRT-profile stream URL (240p-friendly stream for CRT/analog output chains).
    public let crtStreamUrl: String?
    public let tvgId: String?
    public let health: StreamHealthStatus
    public let isLocal: Bool
    public let isWbrbVirtual: Bool
    public let currentProgram: LineupProgram?
    public let nextProgram: LineupProgram?

    public init(
        number: String,
        name: String,
        group: String? = nil,
        tier: ChannelTier,
        sourceId: String? = nil,
        sourceName: String? = nil,
        logoUrl: String? = nil,
        streamUrl: String,
        hlsPath: String? = nil,
        hlsUrl: String? = nil,
        crtStreamPath: String? = nil,
        crtStreamUrl: String? = nil,
        tvgId: String? = nil,
        health: StreamHealthStatus = .unknown,
        isLocal: Bool = false,
        isWbrbVirtual: Bool = false,
        currentProgram: LineupProgram? = nil,
        nextProgram: LineupProgram? = nil
    ) {
        self.number = number
        self.name = name
        self.group = group
        self.tier = tier
        self.sourceId = sourceId
        self.sourceName = sourceName
        self.logoUrl = logoUrl
        self.streamUrl = streamUrl
        self.hlsPath = hlsPath
        self.hlsUrl = hlsUrl
        self.crtStreamPath = crtStreamPath
        self.crtStreamUrl = crtStreamUrl
        self.tvgId = tvgId
        self.health = health
        self.isLocal = isLocal
        self.isWbrbVirtual = isWbrbVirtual
        self.currentProgram = currentProgram
        self.nextProgram = nextProgram
    }

    enum CodingKeys: String, CodingKey {
        case number = "Number"
        case name = "Name"
        case group = "Group"
        case tier = "Tier"
        case sourceId = "SourceId"
        case sourceName = "SourceName"
        case logoUrl = "LogoUrl"
        case streamUrl = "StreamUrl"
        case hlsPath = "HlsPath"
        case hlsUrl = "HlsUrl"
        case crtStreamPath = "CrtStreamPath"
        case crtStreamUrl = "CrtStreamUrl"
        case tvgId = "TvgId"
        case health = "Health"
        case isLocal = "IsLocal"
        case isWbrbVirtual = "IsWbrbVirtual"
        case currentProgram = "CurrentProgram"
        case nextProgram = "NextProgram"
    }
}

/// Response from `GET /emby/RightBack/Client/TopShelf`.
public struct TopShelfResponse: Codable, Sendable, Equatable {
    public let generatedUtc: Date
    public let items: [TopShelfItem]

    public init(generatedUtc: Date, items: [TopShelfItem]) {
        self.generatedUtc = generatedUtc
        self.items = items
    }

    enum CodingKeys: String, CodingKey {
        case generatedUtc = "GeneratedUtc"
        case items = "Items"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.generatedUtc = try c.decode(Date.self, forKey: .generatedUtc)
        self.items = try c.decodeIfPresent([TopShelfItem].self, forKey: .items) ?? []
    }
}

/// Individual Apple TV Top Shelf card item from WBRB v1.1.0.
public struct TopShelfItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sourceId ?? "topshelf")-\(channelNumber)" }

    public let channelNumber: String
    public let channelName: String
    public let sourceId: String?
    public let isLocal: Bool
    public let isWbrbVirtual: Bool
    public let logoUrl: String?
    public let streamUrl: String
    public let programTitle: String?
    public let programSubTitle: String?
    public let programDescription: String?
    public let startUtc: Date?
    public let endUtc: Date?
    public let progressPercent: Double?
    public let artworkUrl: String?
    public let deepLink: String

    public init(
        channelNumber: String,
        channelName: String,
        sourceId: String? = nil,
        isLocal: Bool = false,
        isWbrbVirtual: Bool = false,
        logoUrl: String? = nil,
        streamUrl: String,
        programTitle: String? = nil,
        programSubTitle: String? = nil,
        programDescription: String? = nil,
        startUtc: Date? = nil,
        endUtc: Date? = nil,
        progressPercent: Double? = nil,
        artworkUrl: String? = nil,
        deepLink: String
    ) {
        self.channelNumber = channelNumber
        self.channelName = channelName
        self.sourceId = sourceId
        self.isLocal = isLocal
        self.isWbrbVirtual = isWbrbVirtual
        self.logoUrl = logoUrl
        self.streamUrl = streamUrl
        self.programTitle = programTitle
        self.programSubTitle = programSubTitle
        self.programDescription = programDescription
        self.startUtc = startUtc
        self.endUtc = endUtc
        self.progressPercent = progressPercent
        self.artworkUrl = artworkUrl
        self.deepLink = deepLink
    }

    enum CodingKeys: String, CodingKey {
        case channelNumber = "ChannelNumber"
        case channelName = "ChannelName"
        case sourceId = "SourceId"
        case isLocal = "IsLocal"
        case isWbrbVirtual = "IsWbrbVirtual"
        case logoUrl = "LogoUrl"
        case streamUrl = "StreamUrl"
        case programTitle = "ProgramTitle"
        case programSubTitle = "ProgramSubTitle"
        case programDescription = "ProgramDescription"
        case startUtc = "StartUtc"
        case endUtc = "EndUtc"
        case progressPercent = "ProgressPercent"
        case artworkUrl = "ArtworkUrl"
        case deepLink = "DeepLink"
    }
}

/// Response from `GET /emby/RightBack/Client/Health`.
public struct ClientHealthResponse: Codable, Sendable, Equatable {
    public let generatedUtc: Date
    public let periodicCheckEnabled: Bool
    public let autoHideOfflineStreams: Bool
    public let failureThreshold: Int
    public let lastRunUtc: Date?
    public let lastRunSummary: String?
    public let sources: [SourceHealthSummary]
    public let streams: [StreamHealthEntry]

    public init(
        generatedUtc: Date,
        periodicCheckEnabled: Bool,
        autoHideOfflineStreams: Bool,
        failureThreshold: Int,
        lastRunUtc: Date? = nil,
        lastRunSummary: String? = nil,
        sources: [SourceHealthSummary] = [],
        streams: [StreamHealthEntry] = []
    ) {
        self.generatedUtc = generatedUtc
        self.periodicCheckEnabled = periodicCheckEnabled
        self.autoHideOfflineStreams = autoHideOfflineStreams
        self.failureThreshold = failureThreshold
        self.lastRunUtc = lastRunUtc
        self.lastRunSummary = lastRunSummary
        self.sources = sources
        self.streams = streams
    }

    enum CodingKeys: String, CodingKey {
        case generatedUtc = "GeneratedUtc"
        case periodicCheckEnabled = "PeriodicCheckEnabled"
        case autoHideOfflineStreams = "AutoHideOfflineStreams"
        case failureThreshold = "FailureThreshold"
        case lastRunUtc = "LastRunUtc"
        case lastRunSummary = "LastRunSummary"
        case sources = "Sources"
        case streams = "Streams"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.generatedUtc = try c.decode(Date.self, forKey: .generatedUtc)
        self.periodicCheckEnabled = try c.decodeIfPresent(Bool.self, forKey: .periodicCheckEnabled) ?? false
        self.autoHideOfflineStreams = try c.decodeIfPresent(Bool.self, forKey: .autoHideOfflineStreams) ?? false
        self.failureThreshold = try c.decodeIfPresent(Int.self, forKey: .failureThreshold) ?? 0
        self.lastRunUtc = try c.decodeIfPresent(Date.self, forKey: .lastRunUtc)
        self.lastRunSummary = try c.decodeIfPresent(String.self, forKey: .lastRunSummary)
        self.sources = try c.decodeIfPresent([SourceHealthSummary].self, forKey: .sources) ?? []
        self.streams = try c.decodeIfPresent([StreamHealthEntry].self, forKey: .streams) ?? []
    }
}

/// Per-source stream health rollup.
public struct SourceHealthSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { sourceId }

    public let sourceId: String
    public let total: Int
    public let online: Int
    public let offline: Int
    public let unknown: Int
    public let lastCheckedUtc: Date?

    public init(
        sourceId: String,
        total: Int,
        online: Int,
        offline: Int,
        unknown: Int,
        lastCheckedUtc: Date? = nil
    ) {
        self.sourceId = sourceId
        self.total = total
        self.online = online
        self.offline = offline
        self.unknown = unknown
        self.lastCheckedUtc = lastCheckedUtc
    }

    enum CodingKeys: String, CodingKey {
        case sourceId = "SourceId"
        case total = "Total"
        case online = "Online"
        case offline = "Offline"
        case unknown = "Unknown"
        case lastCheckedUtc = "LastCheckedUtc"
    }
}

/// Per-stream health probe result.
public struct StreamHealthEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sourceId)-\(channelName)" }

    public let sourceId: String
    public let channelName: String
    public let streamUrl: String
    public let status: StreamHealthStatus
    public let consecutiveFailures: Int
    public let lastCheckedUtc: Date?
    public let lastOnlineUtc: Date?
    public let lastStatusCode: Int?
    public let lastError: String?

    public init(
        sourceId: String,
        channelName: String,
        streamUrl: String,
        status: StreamHealthStatus,
        consecutiveFailures: Int = 0,
        lastCheckedUtc: Date? = nil,
        lastOnlineUtc: Date? = nil,
        lastStatusCode: Int? = nil,
        lastError: String? = nil
    ) {
        self.sourceId = sourceId
        self.channelName = channelName
        self.streamUrl = streamUrl
        self.status = status
        self.consecutiveFailures = consecutiveFailures
        self.lastCheckedUtc = lastCheckedUtc
        self.lastOnlineUtc = lastOnlineUtc
        self.lastStatusCode = lastStatusCode
        self.lastError = lastError
    }

    enum CodingKeys: String, CodingKey {
        case sourceId = "SourceId"
        case channelName = "ChannelName"
        case streamUrl = "StreamUrl"
        case status = "Status"
        case consecutiveFailures = "ConsecutiveFailures"
        case lastCheckedUtc = "LastCheckedUtc"
        case lastOnlineUtc = "LastOnlineUtc"
        case lastStatusCode = "LastStatusCode"
        case lastError = "LastError"
    }
}
