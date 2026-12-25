import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension EmbyClient {
    /// `GET /emby/Sessions` — active client sessions, optionally filtered.
    public func fetchSessions(
        controllableByUserId: String? = nil,
        deviceId: String? = nil
    ) async throws -> [EmbySessionInfo] {
        var queryItems: [URLQueryItem] = []
        if let controllableByUserId, !controllableByUserId.isEmpty {
            queryItems.append(URLQueryItem(name: "ControllableByUserId", value: controllableByUserId))
        }
        if let deviceId, !deviceId.isEmpty {
            queryItems.append(URLQueryItem(name: "DeviceId", value: deviceId))
        }
        let request = try makeRequest(path: "/emby/Sessions", queryItems: queryItems)
        return try await sendAndDecode([EmbySessionInfo].self, request: request)
    }

    /// `POST /emby/Sessions/Capabilities/Full` — advertise remote-control support for this device.
    public func postFullCapabilities(
        _ capabilities: EmbySessionCapabilities = .remoteControllablePlayback,
        sessionId: String? = nil
    ) async throws {
        var queryItems: [URLQueryItem] = []
        if let sessionId, !sessionId.isEmpty {
            queryItems.append(URLQueryItem(name: "Id", value: sessionId))
        }
        var request = try makeRequest(
            path: "/emby/Sessions/Capabilities/Full",
            method: "POST",
            queryItems: queryItems
        )
        request.httpBody = try JSONEncoder().encode(capabilities)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try await sendExpectingSuccess(request)
    }

    /// `POST /emby/Sessions/{SessionId}/Playing` — instruct a session to play items or channels.
    public func sendPlayCommand(sessionId: String, request play: EmbyPlayRequest) async throws {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "ItemIds", value: play.itemIds.joined(separator: ",")),
            URLQueryItem(name: "PlayCommand", value: play.playCommand.rawValue)
        ]
        if let startPositionTicks = play.startPositionTicks {
            queryItems.append(URLQueryItem(name: "StartPositionTicks", value: String(startPositionTicks)))
        }
        if let mediaSourceId = play.mediaSourceId, !mediaSourceId.isEmpty {
            queryItems.append(URLQueryItem(name: "MediaSourceId", value: mediaSourceId))
        }
        if let audioStreamIndex = play.audioStreamIndex {
            queryItems.append(URLQueryItem(name: "AudioStreamIndex", value: String(audioStreamIndex)))
        }
        if let subtitleStreamIndex = play.subtitleStreamIndex {
            queryItems.append(URLQueryItem(name: "SubtitleStreamIndex", value: String(subtitleStreamIndex)))
        }
        if let startIndex = play.startIndex {
            queryItems.append(URLQueryItem(name: "StartIndex", value: String(startIndex)))
        }
        let request = try makeRequest(
            path: "/emby/Sessions/\(sessionId)/Playing",
            method: "POST",
            queryItems: queryItems
        )
        try await sendExpectingSuccess(request)
    }

    /// Convenience for companion apps: play one or more item / channel IDs on a session.
    public func sendPlayCommand(
        sessionId: String,
        itemIds: [String],
        playCommand: EmbyPlayCommand = .playNow,
        startPositionTicks: Int64? = nil,
        mediaSourceId: String? = nil
    ) async throws {
        try await sendPlayCommand(
            sessionId: sessionId,
            request: EmbyPlayRequest(
                itemIds: itemIds,
                playCommand: playCommand,
                startPositionTicks: startPositionTicks,
                mediaSourceId: mediaSourceId
            )
        )
    }

    /// `POST /emby/Sessions/{SessionId}/Playing/{Command}` — pause, seek, skip, stop, ...
    public func sendPlaystateCommand(
        sessionId: String,
        command: EmbyPlaystateCommand,
        seekPositionTicks: Int64? = nil
    ) async throws {
        var queryItems: [URLQueryItem] = []
        if let seekPositionTicks {
            queryItems.append(URLQueryItem(name: "SeekPositionTicks", value: String(seekPositionTicks)))
        }
        let request = try makeRequest(
            path: "/emby/Sessions/\(sessionId)/Playing/\(command.rawValue)",
            method: "POST",
            queryItems: queryItems
        )
        try await sendExpectingSuccess(request)
    }

    /// `POST /emby/Sessions/{SessionId}/Command` — general remote-control command.
    public func sendGeneralCommand(sessionId: String, command: EmbyGeneralCommand) async throws {
        var request = try makeRequest(path: "/emby/Sessions/\(sessionId)/Command", method: "POST")
        request.httpBody = try JSONEncoder().encode(command)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try await sendExpectingSuccess(request)
    }

    /// `POST /emby/Sessions/{SessionId}/Message` — display a message on the target client.
    public func sendDisplayMessage(sessionId: String, message: EmbyDisplayMessage) async throws {
        var request = try makeRequest(path: "/emby/Sessions/\(sessionId)/Message", method: "POST")
        request.httpBody = try JSONEncoder().encode(message)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try await sendExpectingSuccess(request)
    }

    /// Dispatches a typed remote-control action to a session.
    public func sendRemoteCommand(sessionId: String, command: EmbyRemoteCommand) async throws {
        switch command {
        case .play(let play):
            try await sendPlayCommand(sessionId: sessionId, request: play)
        case .playstate(let playstate):
            try await sendPlaystateCommand(
                sessionId: sessionId,
                command: playstate.command,
                seekPositionTicks: playstate.seekPositionTicks
            )
        case .general(let general):
            try await sendGeneralCommand(sessionId: sessionId, command: general)
        case .message(let message):
            try await sendDisplayMessage(sessionId: sessionId, message: message)
        }
    }
}
