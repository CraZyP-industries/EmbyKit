import Foundation

// MARK: - Session listing

/// Playback state nested under an Emby session (`PlayState`).
public struct EmbySessionPlayState: Codable, Sendable, Equatable, Hashable {
    public let positionTicks: Int64?
    public let canSeek: Bool?
    public let isPaused: Bool?
    public let isMuted: Bool?
    public let volumeLevel: Int?
    public let audioStreamIndex: Int?
    public let subtitleStreamIndex: Int?
    public let mediaSourceId: String?
    public let playMethod: String?
    public let repeatMode: String?
    public let liveStreamId: String?

    public init(
        positionTicks: Int64? = nil,
        canSeek: Bool? = nil,
        isPaused: Bool? = nil,
        isMuted: Bool? = nil,
        volumeLevel: Int? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        mediaSourceId: String? = nil,
        playMethod: String? = nil,
        repeatMode: String? = nil,
        liveStreamId: String? = nil
    ) {
        self.positionTicks = positionTicks
        self.canSeek = canSeek
        self.isPaused = isPaused
        self.isMuted = isMuted
        self.volumeLevel = volumeLevel
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.mediaSourceId = mediaSourceId
        self.playMethod = playMethod
        self.repeatMode = repeatMode
        self.liveStreamId = liveStreamId
    }

    enum CodingKeys: String, CodingKey {
        case positionTicks = "PositionTicks"
        case canSeek = "CanSeek"
        case isPaused = "IsPaused"
        case isMuted = "IsMuted"
        case volumeLevel = "VolumeLevel"
        case audioStreamIndex = "AudioStreamIndex"
        case subtitleStreamIndex = "SubtitleStreamIndex"
        case mediaSourceId = "MediaSourceId"
        case playMethod = "PlayMethod"
        case repeatMode = "RepeatMode"
        case liveStreamId = "LiveStreamId"
    }
}

/// Now-playing item nested under an Emby session (`NowPlayingItem`).
public struct EmbySessionNowPlayingItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let name: String?
    public let type: String?
    public let mediaType: String?
    public let seriesName: String?
    public let runTimeTicks: Int64?
    public let channelId: String?
    public let channelName: String?
    public let indexNumber: Int?
    public let parentIndexNumber: Int?

    public init(
        id: String,
        name: String? = nil,
        type: String? = nil,
        mediaType: String? = nil,
        seriesName: String? = nil,
        runTimeTicks: Int64? = nil,
        channelId: String? = nil,
        channelName: String? = nil,
        indexNumber: Int? = nil,
        parentIndexNumber: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.mediaType = mediaType
        self.seriesName = seriesName
        self.runTimeTicks = runTimeTicks
        self.channelId = channelId
        self.channelName = channelName
        self.indexNumber = indexNumber
        self.parentIndexNumber = parentIndexNumber
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case type = "Type"
        case mediaType = "MediaType"
        case seriesName = "SeriesName"
        case runTimeTicks = "RunTimeTicks"
        case channelId = "ChannelId"
        case channelName = "ChannelName"
        case indexNumber = "IndexNumber"
        case parentIndexNumber = "ParentIndexNumber"
    }
}

/// Capabilities advertised by a client (`POST /Sessions/Capabilities/Full`).
public struct EmbySessionCapabilities: Codable, Sendable, Equatable, Hashable {
    public var playableMediaTypes: [String]
    public var supportedCommands: [String]
    public var supportsMediaControl: Bool
    public var supportsPersistentIdentifier: Bool
    public var supportsRemoteControl: Bool
    public var appId: String?

    public init(
        playableMediaTypes: [String] = ["Video", "Audio"],
        supportedCommands: [String] = EmbySessionCapabilities.defaultSupportedCommands,
        supportsMediaControl: Bool = true,
        supportsPersistentIdentifier: Bool = true,
        supportsRemoteControl: Bool = true,
        appId: String? = nil
    ) {
        self.playableMediaTypes = playableMediaTypes
        self.supportedCommands = supportedCommands
        self.supportsMediaControl = supportsMediaControl
        self.supportsPersistentIdentifier = supportsPersistentIdentifier
        self.supportsRemoteControl = supportsRemoteControl
        self.appId = appId
    }

    /// Default command set for a tvOS/iOS playback client that accepts remote control.
    public static let defaultSupportedCommands: [String] = [
        "MoveUp", "MoveDown", "MoveLeft", "MoveRight", "Select", "Back", "GoHome",
        "ToggleMute", "Mute", "Unmute", "SetVolume", "VolumeUp", "VolumeDown",
        "DisplayContent", "DisplayMessage", "SetAudioStreamIndex", "SetSubtitleStreamIndex",
        "ToggleOsd", "PlayMediaSource"
    ]

    /// Capabilities a controllable Apple TV / iOS player should advertise.
    public static let remoteControllablePlayback = EmbySessionCapabilities()

    enum CodingKeys: String, CodingKey {
        case playableMediaTypes = "PlayableMediaTypes"
        case supportedCommands = "SupportedCommands"
        case supportsMediaControl = "SupportsMediaControl"
        case supportsPersistentIdentifier = "SupportsPersistentIdentifier"
        case supportsRemoteControl = "SupportsRemoteControl"
        case appId = "AppId"
    }
}

/// One Emby session row from `GET /Sessions`.
public struct EmbySessionInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let userId: String?
    public let userName: String?
    public let client: String?
    public let deviceName: String?
    public let deviceId: String?
    public let applicationVersion: String?
    public let lastActivityDate: Date?
    public let supportsRemoteControl: Bool?
    public let playableMediaTypes: [String]?
    public let supportedCommands: [String]?
    public let playState: EmbySessionPlayState?
    public let nowPlayingItem: EmbySessionNowPlayingItem?
    public let remoteEndPoint: String?
    public let serverId: String?

    public init(
        id: String,
        userId: String? = nil,
        userName: String? = nil,
        client: String? = nil,
        deviceName: String? = nil,
        deviceId: String? = nil,
        applicationVersion: String? = nil,
        lastActivityDate: Date? = nil,
        supportsRemoteControl: Bool? = nil,
        playableMediaTypes: [String]? = nil,
        supportedCommands: [String]? = nil,
        playState: EmbySessionPlayState? = nil,
        nowPlayingItem: EmbySessionNowPlayingItem? = nil,
        remoteEndPoint: String? = nil,
        serverId: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.userName = userName
        self.client = client
        self.deviceName = deviceName
        self.deviceId = deviceId
        self.applicationVersion = applicationVersion
        self.lastActivityDate = lastActivityDate
        self.supportsRemoteControl = supportsRemoteControl
        self.playableMediaTypes = playableMediaTypes
        self.supportedCommands = supportedCommands
        self.playState = playState
        self.nowPlayingItem = nowPlayingItem
        self.remoteEndPoint = remoteEndPoint
        self.serverId = serverId
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case userId = "UserId"
        case userName = "UserName"
        case client = "Client"
        case deviceName = "DeviceName"
        case deviceId = "DeviceId"
        case applicationVersion = "ApplicationVersion"
        case lastActivityDate = "LastActivityDate"
        case supportsRemoteControl = "SupportsRemoteControl"
        case playableMediaTypes = "PlayableMediaTypes"
        case supportedCommands = "SupportedCommands"
        case playState = "PlayState"
        case nowPlayingItem = "NowPlayingItem"
        case remoteEndPoint = "RemoteEndPoint"
        case serverId = "ServerId"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.userId = try container.decodeIfPresent(String.self, forKey: .userId)
        self.userName = try container.decodeIfPresent(String.self, forKey: .userName)
        self.client = try container.decodeIfPresent(String.self, forKey: .client)
        self.deviceName = try container.decodeIfPresent(String.self, forKey: .deviceName)
        self.deviceId = try container.decodeIfPresent(String.self, forKey: .deviceId)
        self.applicationVersion = try container.decodeIfPresent(String.self, forKey: .applicationVersion)
        self.lastActivityDate = try container.decodeIfPresent(Date.self, forKey: .lastActivityDate)
        self.supportsRemoteControl = try container.decodeIfPresent(Bool.self, forKey: .supportsRemoteControl)
        self.playableMediaTypes = try container.decodeIfPresent([String].self, forKey: .playableMediaTypes)
        self.supportedCommands = try container.decodeIfPresent([String].self, forKey: .supportedCommands)
        self.playState = try container.decodeIfPresent(EmbySessionPlayState.self, forKey: .playState)
        self.nowPlayingItem = try container.decodeIfPresent(EmbySessionNowPlayingItem.self, forKey: .nowPlayingItem)
        self.remoteEndPoint = try container.decodeIfPresent(String.self, forKey: .remoteEndPoint)
        self.serverId = try container.decodeIfPresent(String.self, forKey: .serverId)
    }
}

// MARK: - Remote control commands

/// `PlayCommand` values for `POST /Sessions/{SessionId}/Playing`.
public enum EmbyPlayCommand: String, Codable, Sendable, Equatable, Hashable {
    case playNow = "PlayNow"
    case playNext = "PlayNext"
    case playLast = "PlayLast"
}

/// Playstate commands for `POST /Sessions/{SessionId}/Playing/{Command}`.
public enum EmbyPlaystateCommand: String, Codable, Sendable, Equatable, Hashable {
    case pause = "Pause"
    case unpause = "Unpause"
    case playPause = "PlayPause"
    case stop = "Stop"
    case nextTrack = "NextTrack"
    case previousTrack = "PreviousTrack"
    case seek = "Seek"
    case rewind = "Rewind"
    case fastForward = "FastForward"
}

/// Payload of a Play remote-control request / WebSocket `Play` message.
public struct EmbyPlayRequest: Codable, Sendable, Equatable, Hashable {
    public var itemIds: [String]
    public var playCommand: EmbyPlayCommand
    public var startPositionTicks: Int64?
    public var mediaSourceId: String?
    public var audioStreamIndex: Int?
    public var subtitleStreamIndex: Int?
    public var startIndex: Int?
    public var controllingUserId: String?

    public init(
        itemIds: [String],
        playCommand: EmbyPlayCommand = .playNow,
        startPositionTicks: Int64? = nil,
        mediaSourceId: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        startIndex: Int? = nil,
        controllingUserId: String? = nil
    ) {
        self.itemIds = itemIds
        self.playCommand = playCommand
        self.startPositionTicks = startPositionTicks
        self.mediaSourceId = mediaSourceId
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.startIndex = startIndex
        self.controllingUserId = controllingUserId
    }

    enum CodingKeys: String, CodingKey {
        case itemIds = "ItemIds"
        case playCommand = "PlayCommand"
        case startPositionTicks = "StartPositionTicks"
        case mediaSourceId = "MediaSourceId"
        case audioStreamIndex = "AudioStreamIndex"
        case subtitleStreamIndex = "SubtitleStreamIndex"
        case startIndex = "StartIndex"
        case controllingUserId = "ControllingUserId"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.itemIds = try container.decodeIfPresent([String].self, forKey: .itemIds) ?? []
        self.playCommand = try container.decodeIfPresent(EmbyPlayCommand.self, forKey: .playCommand) ?? .playNow
        self.startPositionTicks = try container.decodeIfPresent(Int64.self, forKey: .startPositionTicks)
        self.mediaSourceId = try container.decodeIfPresent(String.self, forKey: .mediaSourceId)
        self.audioStreamIndex = try container.decodeIfPresent(Int.self, forKey: .audioStreamIndex)
        self.subtitleStreamIndex = try container.decodeIfPresent(Int.self, forKey: .subtitleStreamIndex)
        self.startIndex = try container.decodeIfPresent(Int.self, forKey: .startIndex)
        self.controllingUserId = try container.decodeIfPresent(String.self, forKey: .controllingUserId)
    }
}

/// Payload of a Playstate remote-control request / WebSocket `Playstate` message.
public struct EmbyPlaystateRequest: Codable, Sendable, Equatable, Hashable {
    public var command: EmbyPlaystateCommand
    public var seekPositionTicks: Int64?
    public var controllingUserId: String?

    public init(
        command: EmbyPlaystateCommand,
        seekPositionTicks: Int64? = nil,
        controllingUserId: String? = nil
    ) {
        self.command = command
        self.seekPositionTicks = seekPositionTicks
        self.controllingUserId = controllingUserId
    }

    enum CodingKeys: String, CodingKey {
        case command = "Command"
        case seekPositionTicks = "SeekPositionTicks"
        case controllingUserId = "ControllingUserId"
    }
}

/// General remote-control command (`POST /Sessions/{SessionId}/Command`).
public struct EmbyGeneralCommand: Codable, Sendable, Equatable, Hashable {
    public var name: String
    public var arguments: [String: String]
    public var controllingUserId: String?

    public init(name: String, arguments: [String: String] = [:], controllingUserId: String? = nil) {
        self.name = name
        self.arguments = arguments
        self.controllingUserId = controllingUserId
    }

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case arguments = "Arguments"
        case controllingUserId = "ControllingUserId"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.controllingUserId = try container.decodeIfPresent(String.self, forKey: .controllingUserId)
        if let strings = try? container.decode([String: String].self, forKey: .arguments) {
            self.arguments = strings
        } else if let raw = try container.decodeIfPresent([String: EmbyJSONValue].self, forKey: .arguments) {
            self.arguments = raw.mapValues(\.stringValue)
        } else {
            self.arguments = [:]
        }
    }

    public static func named(_ name: String, arguments: [String: String] = [:]) -> EmbyGeneralCommand {
        EmbyGeneralCommand(name: name, arguments: arguments)
    }
}

/// On-screen message (`POST /Sessions/{SessionId}/Message`).
public struct EmbyDisplayMessage: Codable, Sendable, Equatable, Hashable {
    public var header: String?
    public var text: String
    public var timeoutMs: Int?

    public init(header: String? = nil, text: String, timeoutMs: Int? = nil) {
        self.header = header
        self.text = text
        self.timeoutMs = timeoutMs
    }

    enum CodingKeys: String, CodingKey {
        case header = "Header"
        case text = "Text"
        case timeoutMs = "TimeoutMs"
    }
}

/// Discriminated remote-control action a companion app can send to a session.
public enum EmbyRemoteCommand: Sendable, Equatable, Hashable {
    case play(EmbyPlayRequest)
    case playstate(EmbyPlaystateRequest)
    case general(EmbyGeneralCommand)
    case message(EmbyDisplayMessage)
}

/// Loose JSON value used when Emby encodes command arguments as numbers or bools.
enum EmbyJSONValue: Codable, Sendable, Equatable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null

    var stringValue: String {
        switch self {
        case .string(let value): return value
        case .int(let value): return String(value)
        case .double(let value): return String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null: return ""
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .null
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
