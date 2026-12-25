import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor ControlMockTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest) -> HTTPResponseData
    private(set) var requests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) -> HTTPResponseData) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return handler(request)
    }

    func last() -> URLRequest? { requests.last }
}

final class ControlFoundationTests: XCTestCase {
    private let connection = ServerConnection(
        baseURL: URL(string: "http://emby.local:8096")!,
        deviceName: "Test Apple TV",
        deviceId: "test-tv-01"
    )
    private let session = AuthSession(accessToken: "tok-secret-123", userId: "u1", username: "Paul")

    private func client(_ json: String, status: Int = 200) -> (EmbyClient, ControlMockTransport) {
        let transport = ControlMockTransport { _ in HTTPResponseData(data: Data(json.utf8), statusCode: status) }
        return (EmbyClient(connection: connection, session: session, transport: transport), transport)
    }

    // MARK: - Device identity

    func testLegacyInitializerKeepsRightBackDefaults() {
        let legacy = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!)
        XCTAssertEqual(legacy.deviceId, "rightback-tv-default")
        XCTAssertEqual(legacy.deviceName, "Apple TV")
        XCTAssertTrue(legacy.authorizationHeader().contains("DeviceId=\"rightback-tv-default\""))
        XCTAssertTrue(legacy.authorizationHeader().contains("Device=\"Apple TV\""))
    }

    func testPersistedDeviceIdIsStablePerInstall() {
        let suite = "embykit.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = DeviceIdentity.persistedDeviceId(defaults: defaults)
        let second = DeviceIdentity.persistedDeviceId(defaults: defaults)
        XCTAssertEqual(first, second)
        XCTAssertNotNil(UUID(uuidString: first))
        XCTAssertNotEqual(first, "rightback-tv-default")
    }

    func testForCurrentDeviceUsesPersistedIdAndCustomName() {
        let suite = "embykit.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let connection = ServerConnection.forCurrentDevice(
            baseURL: URL(string: "https://emby.example.com:8920")!,
            clientName: "RightBack TV",
            deviceName: "Living Room Apple TV",
            appVersion: "1.1.0",
            defaults: defaults
        )
        XCTAssertEqual(connection.deviceName, "Living Room Apple TV")
        XCTAssertEqual(connection.appVersion, "1.1.0")
        XCTAssertEqual(connection.deviceId, DeviceIdentity.persistedDeviceId(defaults: defaults))
        let header = connection.authorizationHeader(accessToken: "abc")
        XCTAssertTrue(header.contains("Device=\"Living Room Apple TV\""))
        XCTAssertTrue(header.contains("DeviceId=\"\(connection.deviceId)\""))
        XCTAssertTrue(header.contains("Version=\"1.1.0\""))
        XCTAssertTrue(header.contains("Token=\"abc\""))
    }

    func testCurrentDeviceNameIsNonEmpty() {
        XCTAssertFalse(DeviceIdentity.currentDeviceName().isEmpty)
        XCTAssertFalse(DeviceIdentity.generateDeviceId().isEmpty)
    }

    func testWithDeviceIdentityPreservesBaseURL() {
        let updated = connection.withDeviceIdentity(deviceName: "Paul's iPhone", deviceId: "iphone-1", appVersion: "2.0")
        XCTAssertEqual(updated.baseURL, connection.baseURL)
        XCTAssertEqual(updated.deviceName, "Paul's iPhone")
        XCTAssertEqual(updated.deviceId, "iphone-1")
        XCTAssertEqual(updated.appVersion, "2.0")
        XCTAssertEqual(updated.clientName, connection.clientName)
    }

    // MARK: - WebSocket URL

    func testWebSocketURLDerivesWSAndWSS() throws {
        let http = try XCTUnwrap(EmbyWebSocketURL.make(
            baseURL: URL(string: "http://emby.local:8096")!,
            apiKey: "tok",
            deviceId: "dev-1"
        ))
        XCTAssertEqual(http.scheme, "ws")
        XCTAssertEqual(http.host, "emby.local")
        XCTAssertEqual(http.port, 8096)
        XCTAssertEqual(http.path, "/embywebsocket")
        XCTAssertTrue(http.query?.contains("api_key=tok") == true)
        XCTAssertTrue(http.query?.contains("deviceId=dev-1") == true)

        let https = try XCTUnwrap(EmbyWebSocketURL.make(
            baseURL: URL(string: "https://emby.example.com")!,
            apiKey: "tok",
            deviceId: "dev-1"
        ))
        XCTAssertEqual(https.scheme, "wss")
        XCTAssertEqual(https.host, "emby.example.com")
        XCTAssertNil(https.port)
        XCTAssertEqual(https.path, "/embywebsocket")
    }

    func testWebSocketURLPreservesCustomPortAndPathPrefix() throws {
        let url = try XCTUnwrap(EmbyWebSocketURL.make(
            baseURL: URL(string: "https://media.example.com:8920/emby-proxy")!,
            apiKey: "k",
            deviceId: "d"
        ))
        XCTAssertEqual(url.scheme, "wss")
        XCTAssertEqual(url.port, 8920)
        XCTAssertEqual(url.path, "/emby-proxy/embywebsocket")
    }

    func testClientWebSocketURLUsesSessionAndDeviceId() throws {
        let (client, _) = client("[]")
        let url = try XCTUnwrap(client.webSocketURL())
        XCTAssertEqual(url.scheme, "ws")
        XCTAssertTrue(url.absoluteString.contains("api_key=tok-secret-123"))
        XCTAssertTrue(url.absoluteString.contains("deviceId=test-tv-01"))
        XCTAssertNil(EmbyClient(connection: connection).webSocketURL())
    }

    // MARK: - WebSocket parser

    func testParsePlayPlaystateAndGeneralCommand() throws {
        let play = EmbyWebSocketMessageParser.parse("""
        {"MessageType":"Play","Data":{"ItemIds":["ch-4"],"PlayCommand":"PlayNow","StartPositionTicks":0,"MediaSourceId":"ms-1"}}
        """)
        guard case .play(let request) = play else { return XCTFail("expected play, got \(play)") }
        XCTAssertEqual(request.itemIds, ["ch-4"])
        XCTAssertEqual(request.playCommand, .playNow)
        XCTAssertEqual(request.mediaSourceId, "ms-1")

        let playstate = EmbyWebSocketMessageParser.parse("""
        {"MessageType":"Playstate","Data":{"Command":"Seek","SeekPositionTicks":150000000}}
        """)
        guard case .playstate(let state) = playstate else { return XCTFail("expected playstate") }
        XCTAssertEqual(state.command, .seek)
        XCTAssertEqual(state.seekPositionTicks, 150_000_000)

        let general = EmbyWebSocketMessageParser.parse("""
        {"MessageType":"GeneralCommand","Data":{"Name":"SetVolume","Arguments":{"Volume":40}}}
        """)
        guard case .generalCommand(let command) = general else { return XCTFail("expected general") }
        XCTAssertEqual(command.name, "SetVolume")
        XCTAssertEqual(command.arguments["Volume"], "40")
    }

    func testParseKeepAliveSessionsAndServerEvents() {
        XCTAssertEqual(EmbyWebSocketMessageParser.parse(#"{"MessageType":"KeepAlive"}"#), .keepAlive)
        XCTAssertEqual(
            EmbyWebSocketMessageParser.parse(#"{"MessageType":"ForceKeepAlive","Data":60}"#),
            .forceKeepAlive(seconds: 60)
        )
        XCTAssertEqual(
            EmbyWebSocketMessageParser.parse(#"{"MessageType":"ForceKeepAlive","Data":"0,30"}"#),
            .forceKeepAlive(seconds: 30)
        )
        XCTAssertEqual(EmbyWebSocketMessageParser.parse(#"{"MessageType":"UserDataChanged","Data":{}}"#), .userDataChanged)
        XCTAssertEqual(EmbyWebSocketMessageParser.parse(#"{"MessageType":"ServerRestarting"}"#), .serverRestarting)
        XCTAssertEqual(EmbyWebSocketMessageParser.parse(#"{"MessageType":"ServerShuttingDown"}"#), .serverShuttingDown)

        let sessions = EmbyWebSocketMessageParser.parse("""
        {"MessageType":"Sessions","Data":[{"Id":"s1","DeviceName":"Living Room Apple TV","DeviceId":"tv-1","SupportsRemoteControl":true}]}
        """)
        guard case .sessions(let list) = sessions else { return XCTFail("expected sessions") }
        XCTAssertEqual(list.first?.id, "s1")
        XCTAssertEqual(list.first?.deviceName, "Living Room Apple TV")
        XCTAssertEqual(list.first?.supportsRemoteControl, true)
    }

    func testParseUnknownAndMalformedEnvelopes() {
        let unknown = EmbyWebSocketMessageParser.parse(#"{"MessageType":"LibraryChanged","Data":{}}"#)
        guard case .unknown(let type, let raw) = unknown else { return XCTFail("expected unknown") }
        XCTAssertEqual(type, "LibraryChanged")
        XCTAssertTrue(raw.contains("LibraryChanged"))

        let malformed = EmbyWebSocketMessageParser.parse("not-json")
        guard case .unknown(let emptyType, _) = malformed else { return XCTFail("expected unknown") }
        XCTAssertEqual(emptyType, "")
    }

    func testReconnectPolicyExponentialBackoffCaps() {
        let policy = EmbyWebSocketReconnectPolicy(initialDelay: 1, maxDelay: 8, multiplier: 2)
        XCTAssertEqual(policy.delay(forAttempt: 0), 1)
        XCTAssertEqual(policy.delay(forAttempt: 1), 2)
        XCTAssertEqual(policy.delay(forAttempt: 2), 4)
        XCTAssertEqual(policy.delay(forAttempt: 3), 8)
        XCTAssertEqual(policy.delay(forAttempt: 4), 8)
    }

    // MARK: - Sessions REST

    private let sessionJSON = """
    [{
      "Id":"sess-1","UserId":"u1","UserName":"Paul","Client":"RightBack TV",
      "DeviceName":"Living Room Apple TV","DeviceId":"tv-1","ApplicationVersion":"1.1.0",
      "SupportsRemoteControl":true,"PlayableMediaTypes":["Video","Audio"],
      "SupportedCommands":["Pause","PlayPause"],
      "PlayState":{"PositionTicks":120000000,"CanSeek":false,"IsPaused":false,"PlayMethod":"DirectStream","LiveStreamId":"live-9"},
      "NowPlayingItem":{"Id":"ch-4","Name":"WBRB 4.1","Type":"TvChannel","MediaType":"Video","ChannelId":"ch-4"}
    }]
    """

    func testDecodeSessionInfo() throws {
        let sessions = try EmbyJSON.makeDecoder().decode([EmbySessionInfo].self, from: Data(sessionJSON.utf8))
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].id, "sess-1")
        XCTAssertEqual(sessions[0].deviceName, "Living Room Apple TV")
        XCTAssertEqual(sessions[0].playState?.canSeek, false)
        XCTAssertEqual(sessions[0].playState?.liveStreamId, "live-9")
        XCTAssertEqual(sessions[0].nowPlayingItem?.name, "WBRB 4.1")
        XCTAssertEqual(sessions[0].supportsRemoteControl, true)
    }

    func testFetchSessionsSendsFilters() async throws {
        let (client, transport) = client(sessionJSON)
        let sessions = try await client.fetchSessions(controllableByUserId: "u1", deviceId: "tv-1")
        XCTAssertEqual(sessions.first?.id, "sess-1")
        let req = await transport.last()
        XCTAssertEqual(req?.httpMethod, "GET")
        XCTAssertEqual(req?.url?.path, "/emby/Sessions")
        let query = req?.url?.query ?? ""
        XCTAssertTrue(query.contains("ControllableByUserId=u1"))
        XCTAssertTrue(query.contains("DeviceId=tv-1"))
        XCTAssertEqual(req?.value(forHTTPHeaderField: "X-Emby-Token"), "tok-secret-123")
    }

    func testPostFullCapabilitiesEncodesRemoteControlFlags() async throws {
        let (client, transport) = client("", status: 204)
        try await client.postFullCapabilities(.remoteControllablePlayback, sessionId: "sess-1")
        let req = await transport.last()
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/Capabilities/Full")
        XCTAssertTrue(req?.url?.query?.contains("Id=sess-1") == true)
        let body = try XCTUnwrap(req?.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["SupportsMediaControl"] as? Bool, true)
        XCTAssertEqual(json["SupportsRemoteControl"] as? Bool, true)
        XCTAssertEqual(json["PlayableMediaTypes"] as? [String], ["Video", "Audio"])
        let commands = try XCTUnwrap(json["SupportedCommands"] as? [String])
        XCTAssertTrue(commands.contains("MoveUp"))
        XCTAssertTrue(commands.contains("GoHome"))
        XCTAssertTrue(commands.contains("SetVolume"))
    }

    func testRemoteControlDispatchEndpoints() async throws {
        let (client, transport) = client("", status: 204)

        try await client.sendPlayCommand(sessionId: "sess-1", itemIds: ["ch-4", "ch-5"], playCommand: .playNext)
        var req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Playing")
        XCTAssertTrue(req?.url?.query?.contains("ItemIds=ch-4,ch-5") == true)
        XCTAssertTrue(req?.url?.query?.contains("PlayCommand=PlayNext") == true)

        try await client.sendPlaystateCommand(sessionId: "sess-1", command: .seek, seekPositionTicks: 42)
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Playing/Seek")
        XCTAssertTrue(req?.url?.query?.contains("SeekPositionTicks=42") == true)

        try await client.sendPlaystateCommand(sessionId: "sess-1", command: .playPause)
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Playing/PlayPause")

        try await client.sendGeneralCommand(
            sessionId: "sess-1",
            command: EmbyGeneralCommand(name: "SetVolume", arguments: ["Volume": "35"])
        )
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Command")
        var body = try XCTUnwrap(req?.httpBody)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["Name"] as? String, "SetVolume")
        XCTAssertEqual((json["Arguments"] as? [String: String])?["Volume"], "35")

        try await client.sendDisplayMessage(
            sessionId: "sess-1",
            message: EmbyDisplayMessage(header: "RightBack", text: "Paused from iPhone", timeoutMs: 4000)
        )
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Message")
        body = try XCTUnwrap(req?.httpBody)
        json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["Header"] as? String, "RightBack")
        XCTAssertEqual(json["Text"] as? String, "Paused from iPhone")
        XCTAssertEqual(json["TimeoutMs"] as? Int, 4000)

        try await client.sendRemoteCommand(sessionId: "sess-1", command: .playstate(EmbyPlaystateRequest(command: .stop)))
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/sess-1/Playing/Stop")
    }

    func testSessionsRequireAuthentication() async {
        let anon = EmbyClient(connection: connection)
        do {
            _ = try await anon.fetchSessions()
            XCTFail("expected unauthenticated")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .unauthenticated)
        }
    }

    // MARK: - Live TV playback reporting

    func testLiveTVPlaybackReportEncodingKeepsVODDefaults() throws {
        let live = PlaybackReport.liveTV(
            itemId: "ch-4",
            mediaSourceId: "ms-live",
            liveStreamId: "live-9",
            playSessionId: "ps-live",
            playMethod: .directPlay,
            isPaused: true,
            positionTicks: 50
        )
        XCTAssertEqual(live.itemId, "ch-4")
        XCTAssertEqual(live.canSeek, false)
        XCTAssertEqual(live.playMethod, .directPlay)
        let json = live.jsonObject
        XCTAssertEqual(json["ItemId"] as? String, "ch-4")
        XCTAssertEqual(json["MediaSourceId"] as? String, "ms-live")
        XCTAssertEqual(json["LiveStreamId"] as? String, "live-9")
        XCTAssertEqual(json["PlaySessionId"] as? String, "ps-live")
        XCTAssertEqual(json["PlayMethod"] as? String, "DirectPlay")
        XCTAssertEqual(json["CanSeek"] as? Bool, false)
        XCTAssertEqual(json["IsPaused"] as? Bool, true)
        XCTAssertEqual(json["PositionTicks"] as? Int64, 50)

        let vod = PlaybackReport(itemId: "7", mediaSourceId: "ms", playSessionId: "ps", playMethod: .directStream)
        XCTAssertEqual(vod.canSeek, true)
        XCTAssertNil(vod.liveStreamId)
        XCTAssertEqual(vod.jsonObject["CanSeek"] as? Bool, true)
        XCTAssertNil(vod.jsonObject["LiveStreamId"])
        XCTAssertEqual(vod.jsonObject["PlayMethod"] as? String, "DirectStream")
    }

    func testLiveTVPlaybackReportingPostsChannelPayload() async throws {
        let (client, transport) = client("", status: 204)
        let report = PlaybackReport.liveTV(
            itemId: "ch-4",
            mediaSourceId: "ms-live",
            liveStreamId: "live-9",
            playSessionId: "ps-live",
            playMethod: .directStream
        )
        try await client.reportPlaybackStart(report)
        try await client.reportPlaybackProgress(report)
        try await client.reportPlaybackStopped(report)
        let requests = await transport.requests
        XCTAssertEqual(requests.map { $0.url?.path }, [
            "/emby/Sessions/Playing",
            "/emby/Sessions/Playing/Progress",
            "/emby/Sessions/Playing/Stopped"
        ])
        let body = try XCTUnwrap(requests.first?.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["ItemId"] as? String, "ch-4")
        XCTAssertEqual(json["LiveStreamId"] as? String, "live-9")
        XCTAssertEqual(json["CanSeek"] as? Bool, false)
        XCTAssertEqual(json["PlayMethod"] as? String, "DirectStream")
    }
}
