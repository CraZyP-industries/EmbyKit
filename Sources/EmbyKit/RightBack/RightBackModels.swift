import Foundation

/// Feature flags reported by `GET /emby/RightBack/Capabilities`.
/// Missing flags default to `false` so older WBRB servers stay compatible.
public struct CapabilitiesFeatures: Codable, Sendable, Equatable {
    public var breakChapters: Bool
    public var fillerIndex: Bool
    public var fillerBreak: Bool
    public var lineup: Bool
    public var fieldStation42Export: Bool
    public var fillerFormatAudit: Bool
    public var fillerFormatConvert: Bool
    public var debugEndpointsEnabled: Bool
    public var xtreamApi: Bool
    public var liveTvStreamProfiles: Bool
    public var liveTvTimeshift: Bool
    public var liveTvTimeshiftWindowMinutes: Int
    /// Filler staging scan and apply. Absent on older servers; defaults to `false`.
    public var fillerStaging: Bool
    /// Opt-in on-demand live-style broadcast playback (WBRB v1.13.1+). Absent on older servers; defaults to `false`.
    public var onDemandBroadcast: Bool

    public init(
        breakChapters: Bool = false,
        fillerIndex: Bool = false,
        fillerBreak: Bool = false,
        lineup: Bool = false,
        fieldStation42Export: Bool = false,
        fillerFormatAudit: Bool = false,
        fillerFormatConvert: Bool = false,
        debugEndpointsEnabled: Bool = false,
        xtreamApi: Bool = false,
        liveTvStreamProfiles: Bool = false,
        liveTvTimeshift: Bool = false,
        liveTvTimeshiftWindowMinutes: Int = 0,
        fillerStaging: Bool = false,
        onDemandBroadcast: Bool = false
    ) {
        self.breakChapters = breakChapters
        self.fillerIndex = fillerIndex
        self.fillerBreak = fillerBreak
        self.lineup = lineup
        self.fieldStation42Export = fieldStation42Export
        self.fillerFormatAudit = fillerFormatAudit
        self.fillerFormatConvert = fillerFormatConvert
        self.debugEndpointsEnabled = debugEndpointsEnabled
        self.xtreamApi = xtreamApi
        self.liveTvStreamProfiles = liveTvStreamProfiles
        self.liveTvTimeshift = liveTvTimeshift
        self.liveTvTimeshiftWindowMinutes = liveTvTimeshiftWindowMinutes
        self.fillerStaging = fillerStaging
        self.onDemandBroadcast = onDemandBroadcast
    }

    enum CodingKeys: String, CodingKey {
        case breakChapters = "BreakChapters"
        case fillerIndex = "FillerIndex"
        case fillerBreak = "FillerBreak"
        case lineup = "Lineup"
        case fieldStation42Export = "FieldStation42Export"
        case fillerFormatAudit = "FillerFormatAudit"
        case fillerFormatConvert = "FillerFormatConvert"
        case debugEndpointsEnabled = "DebugEndpointsEnabled"
        case xtreamApi = "XtreamApi"
        case liveTvStreamProfiles = "LiveTvStreamProfiles"
        case liveTvTimeshift = "LiveTvTimeshift"
        case liveTvTimeshiftWindowMinutes = "LiveTvTimeshiftWindowMinutes"
        case fillerStaging = "FillerStaging"
        case onDemandBroadcast = "OnDemandBroadcast"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.breakChapters = try c.decodeIfPresent(Bool.self, forKey: .breakChapters) ?? false
        self.fillerIndex = try c.decodeIfPresent(Bool.self, forKey: .fillerIndex) ?? false
        self.fillerBreak = try c.decodeIfPresent(Bool.self, forKey: .fillerBreak) ?? false
        self.lineup = try c.decodeIfPresent(Bool.self, forKey: .lineup) ?? false
        self.fieldStation42Export = try c.decodeIfPresent(Bool.self, forKey: .fieldStation42Export) ?? false
        self.fillerFormatAudit = try c.decodeIfPresent(Bool.self, forKey: .fillerFormatAudit) ?? false
        self.fillerFormatConvert = try c.decodeIfPresent(Bool.self, forKey: .fillerFormatConvert) ?? false
        self.debugEndpointsEnabled = try c.decodeIfPresent(Bool.self, forKey: .debugEndpointsEnabled) ?? false
        self.xtreamApi = try c.decodeIfPresent(Bool.self, forKey: .xtreamApi) ?? false
        self.liveTvStreamProfiles = try c.decodeIfPresent(Bool.self, forKey: .liveTvStreamProfiles) ?? false
        self.liveTvTimeshift = try c.decodeIfPresent(Bool.self, forKey: .liveTvTimeshift) ?? false
        self.liveTvTimeshiftWindowMinutes = try c.decodeIfPresent(Int.self, forKey: .liveTvTimeshiftWindowMinutes) ?? 0
        self.fillerStaging = try c.decodeIfPresent(Bool.self, forKey: .fillerStaging) ?? false
        self.onDemandBroadcast = try c.decodeIfPresent(Bool.self, forKey: .onDemandBroadcast) ?? false
    }

    /// Bool flags only, matching the historical `RightBackCapabilities.features` dictionary.
    public var boolFlags: [String: Bool] {
        [
            "BreakChapters": breakChapters,
            "FillerIndex": fillerIndex,
            "FillerBreak": fillerBreak,
            "Lineup": lineup,
            "FieldStation42Export": fieldStation42Export,
            "FillerFormatAudit": fillerFormatAudit,
            "FillerFormatConvert": fillerFormatConvert,
            "DebugEndpointsEnabled": debugEndpointsEnabled,
            "XtreamApi": xtreamApi,
            "LiveTvStreamProfiles": liveTvStreamProfiles,
            "LiveTvTimeshift": liveTvTimeshift,
            "FillerStaging": fillerStaging,
            "OnDemandBroadcast": onDemandBroadcast
        ]
    }
}

/// Endpoint paths reported by `GET /emby/RightBack/Capabilities`. Paths only, never server file paths.
/// Missing on-demand paths default to the WBRB v1.13.1 routes (without the `/emby` prefix).
public struct CapabilitiesEndpoints: Codable, Sendable, Equatable {
    public var capabilities: String
    public var fillerClips: String
    public var fillerBreak: String
    public var lineup: String
    public var fieldStation42Export: String
    public var fillerAudit: String?
    public var fillerConvert: String?
    public var fillerStagingPreview: String?
    public var fillerStagingScan: String?
    public var fillerStagingApply: String?
    public var xtreamPlayerApi: String?
    public var xtreamPlaylist: String?
    public var xtreamGuide: String?
    public var onDemandSessions: String
    public var onDemandSession: String
    public var onDemandStream: String
    public var onDemandHls: String
    public var onDemandM3u: String

    public init(
        capabilities: String = "/RightBack/Capabilities",
        fillerClips: String = "/Filler/Clips",
        fillerBreak: String = "/Filler/Break",
        lineup: String = "/RightBack/Lineup",
        fieldStation42Export: String = "/RightBack/Export/FieldStation42",
        fillerAudit: String? = nil,
        fillerConvert: String? = nil,
        fillerStagingPreview: String? = nil,
        fillerStagingScan: String? = nil,
        fillerStagingApply: String? = nil,
        xtreamPlayerApi: String? = nil,
        xtreamPlaylist: String? = nil,
        xtreamGuide: String? = nil,
        onDemandSessions: String = "/RightBack/OnDemand/Sessions",
        onDemandSession: String = "/RightBack/OnDemand/{SessionId}",
        onDemandStream: String = "/RightBack/OnDemand/{SessionId}/stream",
        onDemandHls: String = "/RightBack/OnDemand/{SessionId}/live.m3u8",
        onDemandM3u: String = "/RightBack/OnDemand/{SessionId}/channels.m3u"
    ) {
        self.capabilities = capabilities
        self.fillerClips = fillerClips
        self.fillerBreak = fillerBreak
        self.lineup = lineup
        self.fieldStation42Export = fieldStation42Export
        self.fillerAudit = fillerAudit
        self.fillerConvert = fillerConvert
        self.fillerStagingPreview = fillerStagingPreview
        self.fillerStagingScan = fillerStagingScan
        self.fillerStagingApply = fillerStagingApply
        self.xtreamPlayerApi = xtreamPlayerApi
        self.xtreamPlaylist = xtreamPlaylist
        self.xtreamGuide = xtreamGuide
        self.onDemandSessions = onDemandSessions
        self.onDemandSession = onDemandSession
        self.onDemandStream = onDemandStream
        self.onDemandHls = onDemandHls
        self.onDemandM3u = onDemandM3u
    }

    enum CodingKeys: String, CodingKey {
        case capabilities = "Capabilities"
        case fillerClips = "FillerClips"
        case fillerBreak = "FillerBreak"
        case lineup = "Lineup"
        case fieldStation42Export = "FieldStation42Export"
        case fillerAudit = "FillerAudit"
        case fillerConvert = "FillerConvert"
        case fillerStagingPreview = "FillerStagingPreview"
        case fillerStagingScan = "FillerStagingScan"
        case fillerStagingApply = "FillerStagingApply"
        case xtreamPlayerApi = "XtreamPlayerApi"
        case xtreamPlaylist = "XtreamPlaylist"
        case xtreamGuide = "XtreamGuide"
        case onDemandSessions = "OnDemandSessions"
        case onDemandSession = "OnDemandSession"
        case onDemandStream = "OnDemandStream"
        case onDemandHls = "OnDemandHls"
        case onDemandM3u = "OnDemandM3u"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.capabilities = try c.decodeIfPresent(String.self, forKey: .capabilities) ?? "/RightBack/Capabilities"
        self.fillerClips = try c.decodeIfPresent(String.self, forKey: .fillerClips) ?? "/Filler/Clips"
        self.fillerBreak = try c.decodeIfPresent(String.self, forKey: .fillerBreak) ?? "/Filler/Break"
        self.lineup = try c.decodeIfPresent(String.self, forKey: .lineup) ?? "/RightBack/Lineup"
        self.fieldStation42Export = try c.decodeIfPresent(String.self, forKey: .fieldStation42Export) ?? "/RightBack/Export/FieldStation42"
        self.fillerAudit = try c.decodeIfPresent(String.self, forKey: .fillerAudit)
        self.fillerConvert = try c.decodeIfPresent(String.self, forKey: .fillerConvert)
        self.fillerStagingPreview = try c.decodeIfPresent(String.self, forKey: .fillerStagingPreview)
        self.fillerStagingScan = try c.decodeIfPresent(String.self, forKey: .fillerStagingScan)
        self.fillerStagingApply = try c.decodeIfPresent(String.self, forKey: .fillerStagingApply)
        self.xtreamPlayerApi = try c.decodeIfPresent(String.self, forKey: .xtreamPlayerApi)
        self.xtreamPlaylist = try c.decodeIfPresent(String.self, forKey: .xtreamPlaylist)
        self.xtreamGuide = try c.decodeIfPresent(String.self, forKey: .xtreamGuide)
        self.onDemandSessions = try c.decodeIfPresent(String.self, forKey: .onDemandSessions) ?? "/RightBack/OnDemand/Sessions"
        self.onDemandSession = try c.decodeIfPresent(String.self, forKey: .onDemandSession) ?? "/RightBack/OnDemand/{SessionId}"
        self.onDemandStream = try c.decodeIfPresent(String.self, forKey: .onDemandStream) ?? "/RightBack/OnDemand/{SessionId}/stream"
        self.onDemandHls = try c.decodeIfPresent(String.self, forKey: .onDemandHls) ?? "/RightBack/OnDemand/{SessionId}/live.m3u8"
        self.onDemandM3u = try c.decodeIfPresent(String.self, forKey: .onDemandM3u) ?? "/RightBack/OnDemand/{SessionId}/channels.m3u"
    }

    /// Non-nil string paths, matching the historical `RightBackCapabilities.endpoints` dictionary.
    public var pathMap: [String: String] {
        var map: [String: String] = [
            "Capabilities": capabilities,
            "FillerClips": fillerClips,
            "FillerBreak": fillerBreak,
            "Lineup": lineup,
            "FieldStation42Export": fieldStation42Export,
            "OnDemandSessions": onDemandSessions,
            "OnDemandSession": onDemandSession,
            "OnDemandStream": onDemandStream,
            "OnDemandHls": onDemandHls,
            "OnDemandM3u": onDemandM3u
        ]
        if let fillerAudit { map["FillerAudit"] = fillerAudit }
        if let fillerConvert { map["FillerConvert"] = fillerConvert }
        if let fillerStagingPreview { map["FillerStagingPreview"] = fillerStagingPreview }
        if let fillerStagingScan { map["FillerStagingScan"] = fillerStagingScan }
        if let fillerStagingApply { map["FillerStagingApply"] = fillerStagingApply }
        if let xtreamPlayerApi { map["XtreamPlayerApi"] = xtreamPlayerApi }
        if let xtreamPlaylist { map["XtreamPlaylist"] = xtreamPlaylist }
        if let xtreamGuide { map["XtreamGuide"] = xtreamGuide }
        return map
    }
}

/// Capabilities advertised by `GET /emby/RightBack/Capabilities`.
public struct RightBackCapabilities: Codable, Sendable, Equatable {
    public let pluginName: String
    public let pluginId: String?
    public let pluginVersion: String
    public let apiVersion: Int
    public let chapterPrefix: String?
    /// Bool feature flags. Prefer `featureDetails` for typed access, including `OnDemandBroadcast`.
    public let features: [String: Bool]
    /// Advertised endpoint paths. Prefer `endpointDetails` for typed on-demand routes.
    public let endpoints: [String: String]
    public let fillerClipCount: Int?
    /// Typed feature flags with backward-compatible defaults when a key is absent.
    public let featureDetails: CapabilitiesFeatures
    /// Typed endpoint paths with WBRB v1.13.1 on-demand defaults when a key is absent.
    public let endpointDetails: CapabilitiesEndpoints

    public init(
        pluginName: String,
        pluginId: String? = nil,
        pluginVersion: String,
        apiVersion: Int,
        chapterPrefix: String? = nil,
        features: [String: Bool] = [:],
        endpoints: [String: String] = [:],
        fillerClipCount: Int? = nil,
        featureDetails: CapabilitiesFeatures? = nil,
        endpointDetails: CapabilitiesEndpoints? = nil
    ) {
        self.pluginName = pluginName
        self.pluginId = pluginId
        self.pluginVersion = pluginVersion
        self.apiVersion = apiVersion
        self.chapterPrefix = chapterPrefix
        self.features = features
        self.endpoints = endpoints
        self.fillerClipCount = fillerClipCount
        self.featureDetails = featureDetails ?? CapabilitiesFeatures(
            breakChapters: features["BreakChapters"] ?? false,
            fillerIndex: features["FillerIndex"] ?? false,
            fillerBreak: features["FillerBreak"] ?? false,
            lineup: features["Lineup"] ?? false,
            fieldStation42Export: features["FieldStation42Export"] ?? false,
            fillerFormatAudit: features["FillerFormatAudit"] ?? false,
            fillerFormatConvert: features["FillerFormatConvert"] ?? false,
            debugEndpointsEnabled: features["DebugEndpointsEnabled"] ?? false,
            xtreamApi: features["XtreamApi"] ?? false,
            liveTvStreamProfiles: features["LiveTvStreamProfiles"] ?? false,
            liveTvTimeshift: features["LiveTvTimeshift"] ?? false,
            fillerStaging: features["FillerStaging"] ?? false,
            onDemandBroadcast: features["OnDemandBroadcast"] ?? false
        )
        self.endpointDetails = endpointDetails ?? CapabilitiesEndpoints(
            capabilities: endpoints["Capabilities"] ?? "/RightBack/Capabilities",
            fillerClips: endpoints["FillerClips"] ?? "/Filler/Clips",
            fillerBreak: endpoints["FillerBreak"] ?? "/Filler/Break",
            lineup: endpoints["Lineup"] ?? "/RightBack/Lineup",
            fieldStation42Export: endpoints["FieldStation42Export"] ?? "/RightBack/Export/FieldStation42",
            fillerAudit: endpoints["FillerAudit"],
            fillerConvert: endpoints["FillerConvert"],
            fillerStagingPreview: endpoints["FillerStagingPreview"],
            fillerStagingScan: endpoints["FillerStagingScan"],
            fillerStagingApply: endpoints["FillerStagingApply"],
            xtreamPlayerApi: endpoints["XtreamPlayerApi"],
            xtreamPlaylist: endpoints["XtreamPlaylist"],
            xtreamGuide: endpoints["XtreamGuide"],
            onDemandSessions: endpoints["OnDemandSessions"] ?? "/RightBack/OnDemand/Sessions",
            onDemandSession: endpoints["OnDemandSession"] ?? "/RightBack/OnDemand/{SessionId}",
            onDemandStream: endpoints["OnDemandStream"] ?? "/RightBack/OnDemand/{SessionId}/stream",
            onDemandHls: endpoints["OnDemandHls"] ?? "/RightBack/OnDemand/{SessionId}/live.m3u8",
            onDemandM3u: endpoints["OnDemandM3u"] ?? "/RightBack/OnDemand/{SessionId}/channels.m3u"
        )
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
        self.featureDetails = try c.decodeIfPresent(CapabilitiesFeatures.self, forKey: .features) ?? CapabilitiesFeatures()
        if c.contains(.features) {
            self.features = try Self.decodeBoolMap(from: c.superDecoder(forKey: .features))
        } else {
            self.features = [:]
        }
        self.endpointDetails = try c.decodeIfPresent(CapabilitiesEndpoints.self, forKey: .endpoints) ?? CapabilitiesEndpoints()
        if c.contains(.endpoints) {
            self.endpoints = try Self.decodeStringMap(from: c.superDecoder(forKey: .endpoints))
        } else {
            self.endpoints = [:]
        }
        self.fillerClipCount = try c.decodeIfPresent(Int.self, forKey: .fillerClipCount)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pluginName, forKey: .pluginName)
        try c.encodeIfPresent(pluginId, forKey: .pluginId)
        try c.encode(pluginVersion, forKey: .pluginVersion)
        try c.encode(apiVersion, forKey: .apiVersion)
        try c.encodeIfPresent(chapterPrefix, forKey: .chapterPrefix)
        try c.encode(features, forKey: .features)
        try c.encode(endpoints, forKey: .endpoints)
        try c.encodeIfPresent(fillerClipCount, forKey: .fillerClipCount)
    }

    /// Collects Bool values from a Features object, skipping ints such as `LiveTvTimeshiftWindowMinutes`.
    private static func decodeBoolMap(from decoder: any Decoder) throws -> [String: Bool] {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        var map: [String: Bool] = [:]
        for key in container.allKeys {
            if let value = try? container.decode(Bool.self, forKey: key) {
                map[key.stringValue] = value
            }
        }
        return map
    }

    /// Collects String values from an Endpoints object, skipping JSON nulls.
    private static func decodeStringMap(from decoder: any Decoder) throws -> [String: String] {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        var map: [String: String] = [:]
        for key in container.allKeys {
            if let value = try? container.decode(String.self, forKey: key) {
                map[key.stringValue] = value
            }
        }
        return map
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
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

    /// true when the channel name, group, source, tvg-id, or now/next metadata looks holiday or seasonal.
    /// Does not change `ChannelTier` decoding: a custom virtual channel stays `.custom`.
    public var isHolidayChannel: Bool {
        LineupChannel.matchesHolidayKeywords(holidaySearchHaystack)
    }

    private var holidaySearchHaystack: String {
        [
            name,
            group,
            sourceId,
            sourceName,
            tvgId,
            currentProgram?.title,
            currentProgram?.subTitle,
            currentProgram?.description,
            nextProgram?.title,
            nextProgram?.subTitle,
            nextProgram?.description
        ]
        .compactMap { $0 }
        .joined(separator: " ")
    }

    static let holidayKeywords: [String] = [
        "christmas",
        "xmas",
        "holiday",
        "halloween",
        "thanksgiving",
        "seasonal",
        "santa",
        "yule",
        "noel",
        "winter wonderland",
        "holiday classics"
    ]

    static func matchesHolidayKeywords(_ raw: String) -> Bool {
        let haystack = raw.lowercased()
        return holidayKeywords.contains { haystack.contains($0) }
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
