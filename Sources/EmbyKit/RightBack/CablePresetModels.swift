import Foundation

// WBRB v1.2.0 Classic Cable Presets.
//   GET  /emby/RightBack/LiveTv/CablePresets?zip=<zip>&mode=<digital|classic-cable|crt-uhf>[&dma=<code>]   (admin token)
//   POST /emby/RightBack/LiveTv/CablePresets/Apply                                                         (admin token)
// Field names verified against a live WBRB v1.2.0 server.

/// Channel-numbering mode for Classic Cable Presets.
public enum CablePresetMode: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    /// Digital-era numbering (200-299), e.g. MTV on 201.
    case digital
    /// Market-aware classic cable numbering, e.g. MTV on 33.
    case classicCable = "classic-cable"
    /// Non-adjacent UHF numbering for CRT/analog output chains, e.g. MTV on 14.
    case crtUHF = "crt-uhf"

    /// Tolerant decoding: unknown modes fall back to `.digital` (the server default).
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CablePresetMode(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .digital
    }

    public var displayName: String {
        switch self {
        case .digital: return "Digital"
        case .classicCable: return "Classic Cable"
        case .crtUHF: return "CRT / UHF"
        }
    }
}

/// One Classic Cable preset (MTV, Nickelodeon, TNT, ...) as returned by `GET /LiveTv/CablePresets`.
public struct CablePreset: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let description: String
    /// Always "cable" on v1.2.0.
    public let tier: ChannelTier
    /// "Episode", "Movie" or "Mixed".
    public let contentType: String
    public let stationAlias: String?
    public let defaultDecade: String?
    public let breakTargetSeconds: Int
    public let includeGenres: [String]
    public let includeTags: [String]
    public let defaultDigitalNumber: Int
    public let defaultClassicCableNumber: Int
    /// The channel number to use in the requested mode, already shifted away from the market's locals.
    public let suggestedNumber: String
    /// true when `suggestedNumber` was moved because the default collided with a local channel.
    public let shifted: Bool
    public let note: String?
    /// true when the preset is already in the server's channel list and enabled.
    public let enabled: Bool
    /// The number the preset currently has in the server's channel list (nil when it is not configured).
    public let currentNumber: String?

    public init(
        id: String,
        name: String,
        description: String = "",
        tier: ChannelTier = .cable,
        contentType: String = "Episode",
        stationAlias: String? = nil,
        defaultDecade: String? = nil,
        breakTargetSeconds: Int = 60,
        includeGenres: [String] = [],
        includeTags: [String] = [],
        defaultDigitalNumber: Int = 0,
        defaultClassicCableNumber: Int = 0,
        suggestedNumber: String,
        shifted: Bool = false,
        note: String? = nil,
        enabled: Bool = false,
        currentNumber: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.tier = tier
        self.contentType = contentType
        self.stationAlias = stationAlias
        self.defaultDecade = defaultDecade
        self.breakTargetSeconds = breakTargetSeconds
        self.includeGenres = includeGenres
        self.includeTags = includeTags
        self.defaultDigitalNumber = defaultDigitalNumber
        self.defaultClassicCableNumber = defaultClassicCableNumber
        self.suggestedNumber = suggestedNumber
        self.shifted = shifted
        self.note = note
        self.enabled = enabled
        self.currentNumber = currentNumber
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case description = "Description"
        case tier = "Tier"
        case contentType = "ContentType"
        case stationAlias = "StationAlias"
        case defaultDecade = "DefaultDecade"
        case breakTargetSeconds = "BreakTargetSeconds"
        case includeGenres = "IncludeGenres"
        case includeTags = "IncludeTags"
        case defaultDigitalNumber = "DefaultDigitalNumber"
        case defaultClassicCableNumber = "DefaultClassicCableNumber"
        case suggestedNumber = "SuggestedNumber"
        case shifted = "Shifted"
        case note = "Note"
        case enabled = "Enabled"
        case currentNumber = "CurrentNumber"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.tier = try c.decodeIfPresent(ChannelTier.self, forKey: .tier) ?? .cable
        self.contentType = try c.decodeIfPresent(String.self, forKey: .contentType) ?? "Episode"
        self.stationAlias = try c.decodeIfPresent(String.self, forKey: .stationAlias)
        self.defaultDecade = try c.decodeIfPresent(String.self, forKey: .defaultDecade)
        self.breakTargetSeconds = try c.decodeIfPresent(Int.self, forKey: .breakTargetSeconds) ?? 60
        self.includeGenres = try c.decodeIfPresent([String].self, forKey: .includeGenres) ?? []
        self.includeTags = try c.decodeIfPresent([String].self, forKey: .includeTags) ?? []
        self.defaultDigitalNumber = try c.decodeIfPresent(Int.self, forKey: .defaultDigitalNumber) ?? 0
        self.defaultClassicCableNumber = try c.decodeIfPresent(Int.self, forKey: .defaultClassicCableNumber) ?? 0
        self.currentNumber = try c.decodeIfPresent(String.self, forKey: .currentNumber)
        self.suggestedNumber = try c.decodeIfPresent(String.self, forKey: .suggestedNumber)
            ?? self.currentNumber
            ?? String(self.defaultDigitalNumber)
        self.shifted = try c.decodeIfPresent(Bool.self, forKey: .shifted) ?? false
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    }
}

/// Response from `GET /emby/RightBack/LiveTv/CablePresets`.
public struct CablePresetsResponse: Codable, Sendable, Equatable {
    public let zipCode: String
    /// Nielsen DMA code of the market (501 = New York), nil when the ZIP could not be resolved.
    public let dmaCode: Int?
    public let marketName: String
    public let mode: CablePresetMode
    /// Local broadcast channel numbers of the home market; presets never take these.
    public let marketLocalNumbers: [String]
    /// Every number the suggestions avoid: market locals plus other configured channels.
    public let reservedNumbers: [String]
    public let notes: [String]
    public let presets: [CablePreset]

    public init(
        zipCode: String,
        dmaCode: Int? = nil,
        marketName: String = "",
        mode: CablePresetMode = .digital,
        marketLocalNumbers: [String] = [],
        reservedNumbers: [String] = [],
        notes: [String] = [],
        presets: [CablePreset] = []
    ) {
        self.zipCode = zipCode
        self.dmaCode = dmaCode
        self.marketName = marketName
        self.mode = mode
        self.marketLocalNumbers = marketLocalNumbers
        self.reservedNumbers = reservedNumbers
        self.notes = notes
        self.presets = presets
    }

    enum CodingKeys: String, CodingKey {
        case zipCode = "ZipCode"
        case dmaCode = "DmaCode"
        case marketName = "MarketName"
        case mode = "Mode"
        case marketLocalNumbers = "MarketLocalNumbers"
        case reservedNumbers = "ReservedNumbers"
        case notes = "Notes"
        case presets = "Presets"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.zipCode = try c.decodeIfPresent(String.self, forKey: .zipCode) ?? ""
        self.dmaCode = try c.decodeIfPresent(Int.self, forKey: .dmaCode)
        self.marketName = try c.decodeIfPresent(String.self, forKey: .marketName) ?? ""
        self.mode = try c.decodeIfPresent(CablePresetMode.self, forKey: .mode) ?? .digital
        self.marketLocalNumbers = try c.decodeIfPresent([String].self, forKey: .marketLocalNumbers) ?? []
        self.reservedNumbers = try c.decodeIfPresent([String].self, forKey: .reservedNumbers) ?? []
        self.notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        self.presets = try c.decodeIfPresent([CablePreset].self, forKey: .presets) ?? []
    }
}

/// Body of `POST /emby/RightBack/LiveTv/CablePresets/Apply`. Merges the selected presets into the server's channel list
/// without removing locals or custom channels. **This mutates the server configuration** - only send it after an
/// explicit user confirmation.
public struct CablePresetsApplyRequest: Codable, Sendable, Equatable {
    public var zip: String?
    public var dma: Int?
    public var mode: CablePresetMode
    /// Preset ids to enable, e.g. ["mtv", "nickelodeon"].
    public var presetIds: [String]
    /// Optional preset id -> channel number override; the server ignores it when it collides with a local channel.
    public var customNumbers: [String: String]?
    /// When true, cable preset channels that are not in `presetIds` are removed (locals and custom channels never are).
    public var removeUnselected: Bool?
    /// Server default true: if a genre filter matches nothing in the library, play all library content instead of nothing.
    public var fallbackToAllWhenEmpty: Bool?

    public init(
        zip: String? = nil,
        dma: Int? = nil,
        mode: CablePresetMode = .digital,
        presetIds: [String],
        customNumbers: [String: String]? = nil,
        removeUnselected: Bool? = nil,
        fallbackToAllWhenEmpty: Bool? = nil
    ) {
        self.zip = zip
        self.dma = dma
        self.mode = mode
        self.presetIds = presetIds
        self.customNumbers = customNumbers
        self.removeUnselected = removeUnselected
        self.fallbackToAllWhenEmpty = fallbackToAllWhenEmpty
    }

    enum CodingKeys: String, CodingKey {
        case zip = "Zip"
        case dma = "Dma"
        case mode = "Mode"
        case presetIds = "PresetIds"
        case customNumbers = "CustomNumbers"
        case removeUnselected = "RemoveUnselected"
        case fallbackToAllWhenEmpty = "FallbackToAllWhenEmpty"
    }
}

/// One channel assignment returned by the Apply endpoint.
public struct CablePresetAssignment: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let number: String
    public let preferredNumber: String?
    public let shifted: Bool
    public let isCustom: Bool
    public let note: String?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case number = "Number"
        case preferredNumber = "PreferredNumber"
        case shifted = "Shifted"
        case isCustom = "IsCustom"
        case note = "Note"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? self.id
        self.number = try c.decodeIfPresent(String.self, forKey: .number) ?? ""
        self.preferredNumber = try c.decodeIfPresent(String.self, forKey: .preferredNumber)
        self.shifted = try c.decodeIfPresent(Bool.self, forKey: .shifted) ?? false
        self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
    }
}

/// Response from `POST /emby/RightBack/LiveTv/CablePresets/Apply`.
public struct CablePresetsApplyResponse: Codable, Sendable, Equatable {
    public let mode: CablePresetMode
    public let marketName: String
    public let dmaCode: Int?
    public let assignments: [CablePresetAssignment]
    public let addedIds: [String]
    public let updatedIds: [String]
    public let removedIds: [String]
    public let skippedIds: [String]
    public let notes: [String]
    public let totalChannels: Int

    enum CodingKeys: String, CodingKey {
        case mode = "Mode"
        case marketName = "MarketName"
        case dmaCode = "DmaCode"
        case assignments = "Assignments"
        case addedIds = "AddedIds"
        case updatedIds = "UpdatedIds"
        case removedIds = "RemovedIds"
        case skippedIds = "SkippedIds"
        case notes = "Notes"
        case totalChannels = "TotalChannels"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try c.decodeIfPresent(CablePresetMode.self, forKey: .mode) ?? .digital
        self.marketName = try c.decodeIfPresent(String.self, forKey: .marketName) ?? ""
        self.dmaCode = try c.decodeIfPresent(Int.self, forKey: .dmaCode)
        self.assignments = try c.decodeIfPresent([CablePresetAssignment].self, forKey: .assignments) ?? []
        self.addedIds = try c.decodeIfPresent([String].self, forKey: .addedIds) ?? []
        self.updatedIds = try c.decodeIfPresent([String].self, forKey: .updatedIds) ?? []
        self.removedIds = try c.decodeIfPresent([String].self, forKey: .removedIds) ?? []
        self.skippedIds = try c.decodeIfPresent([String].self, forKey: .skippedIds) ?? []
        self.notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        self.totalChannels = try c.decodeIfPresent(Int.self, forKey: .totalChannels) ?? 0
    }
}

extension RightBackClient {
    /// Fetches the Classic Cable presets with market-aware suggested channel numbers (admin token required).
    /// `GET /emby/RightBack/LiveTv/CablePresets?zip=<zip>&mode=<mode>` - read-only, never changes the server.
    public func fetchCablePresets(
        zip: String? = nil,
        mode: CablePresetMode = .digital,
        dma: Int? = nil
    ) async throws -> CablePresetsResponse {
        var query: [URLQueryItem] = []
        if let zip = zip?.trimmingCharacters(in: .whitespacesAndNewlines), !zip.isEmpty {
            query.append(URLQueryItem(name: "zip", value: zip))
        }
        if let dma {
            query.append(URLQueryItem(name: "dma", value: String(dma)))
        }
        query.append(URLQueryItem(name: "mode", value: mode.rawValue))
        return try await getCablePresets(queryItems: query)
    }

    /// Applies the selected presets (`POST /emby/RightBack/LiveTv/CablePresets/Apply`). **Mutates the server's channel
    /// list** - call only after explicit user confirmation.
    public func applyCablePresets(_ request: CablePresetsApplyRequest) async throws -> CablePresetsApplyResponse {
        try await postCablePresetsApply(request)
    }

    /// Convenience overload of `applyCablePresets(_:)`.
    public func applyCablePresets(
        zip: String? = nil,
        mode: CablePresetMode = .digital,
        presetIds: [String],
        customNumbers: [String: String]? = nil,
        removeUnselected: Bool? = nil,
        fallbackToAllWhenEmpty: Bool? = nil
    ) async throws -> CablePresetsApplyResponse {
        try await applyCablePresets(CablePresetsApplyRequest(
            zip: zip, mode: mode, presetIds: presetIds, customNumbers: customNumbers,
            removeUnselected: removeUnselected, fallbackToAllWhenEmpty: fallbackToAllWhenEmpty
        ))
    }
}
