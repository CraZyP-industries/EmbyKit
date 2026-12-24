import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor OnDemandMockTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest) async throws -> HTTPResponseData
    private(set) var requests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) async throws -> HTTPResponseData) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return try await handler(request)
    }

    func last() -> URLRequest? { requests.last }
}

/// WBRB v1.13.1 Phase 4 on-demand live-style broadcast client coverage.
final class OnDemandBroadcastTests: XCTestCase {
    private let decoder = EmbyJSON.makeDecoder()
    private let connection = ServerConnection(
        baseURL: URL(string: "http://emby.local:9096")!,
        clientName: "RightBack TV",
        deviceName: "Test Apple TV",
        deviceId: "test-tv-ondemand",
        appVersion: "1.13.1"
    )
    private let session = AuthSession(accessToken: "mock-ondemand-token", userId: "u1", username: "Admin")

    private let sessionJSON = #"""
    {"SessionId":"abc123","ItemId":"movie-9","Title":"Holiday Inn","PlannedDurationSeconds":6120.5,
     "BreakCount":4,"IsInfiniteStream":true,"PauseAllowed":true,
     "StreamPath":"/RightBack/OnDemand/abc123/stream",
     "HlsPath":"/RightBack/OnDemand/abc123/live.m3u8",
     "M3uPath":"/RightBack/OnDemand/abc123/channels.m3u",
     "StatusPath":"/RightBack/OnDemand/abc123",
     "StopPath":"/RightBack/OnDemand/abc123/Stop"}
    """#

    private func sampleSession() throws -> OnDemandSessionResponse {
        try decoder.decode(OnDemandSessionResponse.self, from: Data(sessionJSON.utf8))
    }

    // MARK: Capabilities

    func testOlderCapabilitiesWithoutOnDemandBroadcastDefaultFalse() throws {
        let json = """
        {
          "PluginName": "We'll Be Right Back",
          "PluginVersion": "1.1.0.0",
          "ApiVersion": 1,
          "Features": { "BreakChapters": true, "Lineup": true },
          "Endpoints": { "Capabilities": "/RightBack/Capabilities", "Lineup": "/RightBack/Lineup" }
        }
        """.data(using: .utf8)!

        let caps = try decoder.decode(RightBackCapabilities.self, from: json)
        XCTAssertEqual(caps.features["Lineup"], true)
        XCTAssertNil(caps.features["OnDemandBroadcast"])
        XCTAssertFalse(caps.featureDetails.onDemandBroadcast)
        XCTAssertFalse(caps.featureDetails.fillerStaging)
        XCTAssertEqual(caps.endpointDetails.onDemandSessions, "/RightBack/OnDemand/Sessions")
        XCTAssertEqual(caps.endpointDetails.onDemandHls, "/RightBack/OnDemand/{SessionId}/live.m3u8")
        XCTAssertEqual(caps.endpoints["Lineup"], "/RightBack/Lineup")
        XCTAssertNil(caps.endpoints["OnDemandSessions"])
    }

    func testV1131CapabilitiesDecodeOnDemandBroadcastAndMixedFeatureTypes() throws {
        let json = """
        {
          "PluginName": "We'll Be Right Back",
          "PluginId": "b7d484d4-4e2a-45b2-af81-be8376a07cee",
          "PluginVersion": "1.13.1.0",
          "ApiVersion": 1,
          "ChapterPrefix": "WBRB Break",
          "Features": {
            "BreakChapters": true,
            "Lineup": true,
            "FillerStaging": true,
            "OnDemandBroadcast": true,
            "LiveTvTimeshift": false,
            "LiveTvTimeshiftWindowMinutes": 0
          },
          "Endpoints": {
            "Capabilities": "/RightBack/Capabilities",
            "Lineup": "/RightBack/Lineup",
            "FillerAudit": null,
            "OnDemandSessions": "/RightBack/OnDemand/Sessions",
            "OnDemandSession": "/RightBack/OnDemand/{SessionId}",
            "OnDemandStream": "/RightBack/OnDemand/{SessionId}/stream",
            "OnDemandHls": "/RightBack/OnDemand/{SessionId}/live.m3u8",
            "OnDemandM3u": "/RightBack/OnDemand/{SessionId}/channels.m3u"
          },
          "FillerClipCount": 12
        }
        """.data(using: .utf8)!

        let caps = try decoder.decode(RightBackCapabilities.self, from: json)
        XCTAssertEqual(caps.pluginVersion, "1.13.1.0")
        XCTAssertEqual(caps.features["OnDemandBroadcast"], true)
        XCTAssertEqual(caps.features["FillerStaging"], true)
        XCTAssertNil(caps.features["LiveTvTimeshiftWindowMinutes"], "int feature values stay out of the bool dictionary")
        XCTAssertTrue(caps.featureDetails.onDemandBroadcast)
        XCTAssertTrue(caps.featureDetails.fillerStaging)
        XCTAssertEqual(caps.featureDetails.liveTvTimeshiftWindowMinutes, 0)
        XCTAssertEqual(caps.endpoints["OnDemandSessions"], "/RightBack/OnDemand/Sessions")
        XCTAssertNil(caps.endpoints["FillerAudit"])
        XCTAssertEqual(caps.endpointDetails.onDemandStream, "/RightBack/OnDemand/{SessionId}/stream")
        XCTAssertEqual(caps.endpointDetails.onDemandM3u, "/RightBack/OnDemand/{SessionId}/channels.m3u")
        XCTAssertEqual(caps.fillerClipCount, 12)
    }

    func testCapabilitiesMissingFeaturesObjectDefaultsOnDemandOff() throws {
        let json = #"{"PluginName":"We'll Be Right Back","PluginVersion":"1.0.0.0"}"#.data(using: .utf8)!
        let caps = try decoder.decode(RightBackCapabilities.self, from: json)
        XCTAssertTrue(caps.features.isEmpty)
        XCTAssertFalse(caps.featureDetails.onDemandBroadcast)
        XCTAssertFalse(caps.featureDetails.fillerStaging)
        XCTAssertEqual(caps.endpointDetails.onDemandSession, "/RightBack/OnDemand/{SessionId}")
    }

    // MARK: Request / response coding

    func testOnDemandSessionRequestEncodesPascalCaseAndOmitsNils() throws {
        let request = OnDemandSessionRequest(itemId: "movie-9", channel: "101", decade: 1980, market: "NY", profile: "crt", breakSeconds: 90)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(json["ItemId"] as? String, "movie-9")
        XCTAssertEqual(json["Channel"] as? String, "101")
        XCTAssertEqual(json["Decade"] as? Int, 1980)
        XCTAssertEqual(json["Market"] as? String, "NY")
        XCTAssertEqual(json["Profile"] as? String, "crt")
        XCTAssertEqual(json["BreakSeconds"] as? Int, 90)
        XCTAssertNil(json["itemId"])

        let minimal = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            OnDemandSessionRequest(itemId: "ep-1")
        )) as? [String: Any])
        XCTAssertEqual(Set(minimal.keys), ["ItemId"])
    }

    func testOnDemandSessionResponseDecodesServerPayload() throws {
        let response = try sampleSession()
        XCTAssertEqual(response.sessionId, "abc123")
        XCTAssertEqual(response.itemId, "movie-9")
        XCTAssertEqual(response.title, "Holiday Inn")
        XCTAssertEqual(response.plannedDurationSeconds, 6120.5)
        XCTAssertEqual(response.breakCount, 4)
        XCTAssertTrue(response.isInfiniteStream)
        XCTAssertTrue(response.pauseAllowed)
        XCTAssertEqual(response.hlsPath, "/RightBack/OnDemand/abc123/live.m3u8")
        XCTAssertEqual(response.streamPath, "/RightBack/OnDemand/abc123/stream")
        XCTAssertEqual(response.m3uPath, "/RightBack/OnDemand/abc123/channels.m3u")
        XCTAssertEqual(response.statusPath, "/RightBack/OnDemand/abc123")
        XCTAssertEqual(response.stopPath, "/RightBack/OnDemand/abc123/Stop")
    }

    func testOnDemandSessionStatusDecodesAndAcceptsIntegerSeconds() throws {
        let json = #"""
        {"SessionId":"abc123","ItemId":"movie-9","Title":"Holiday Inn","CurrentSlice":"Filler",
         "PositionSeconds":120,"RemainingSeconds":6000,"PlannedDurationSeconds":6120,
         "Ended":false,"PauseAllowed":true,"IsInfiniteStream":true}
        """#
        let status = try decoder.decode(OnDemandSessionStatus.self, from: Data(json.utf8))
        XCTAssertEqual(status.sessionId, "abc123")
        XCTAssertEqual(status.currentSlice, "Filler")
        XCTAssertEqual(status.positionSeconds, 120)
        XCTAssertEqual(status.remainingSeconds, 6000)
        XCTAssertEqual(status.plannedDurationSeconds, 6120)
        XCTAssertFalse(status.ended)
        XCTAssertTrue(status.pauseAllowed)
        XCTAssertTrue(status.isInfiniteStream)
    }

    func testCreateResponseAliasMatchesServerName() throws {
        let created = try decoder.decode(OnDemandSessionCreateResponse.self, from: Data(sessionJSON.utf8))
        XCTAssertEqual(created.sessionId, "abc123")
        let statusJSON = #"{"SessionId":"abc123","ItemId":"movie-9","Title":"Holiday Inn","CurrentSlice":"Content","PositionSeconds":1.5,"RemainingSeconds":2.5,"PlannedDurationSeconds":4,"Ended":false}"#
        let status = try decoder.decode(OnDemandSessionStatusResponse.self, from: Data(statusJSON.utf8))
        XCTAssertEqual(status.currentSlice, "Content")
        XCTAssertTrue(status.pauseAllowed)
    }

    // MARK: URL construction

    func testRelativeOnDemandPathsGainSingleEmbyPrefixAndApiKey() throws {
        let created = try sampleSession()
        let base = URL(string: "http://emby.local:9096")!
        let hls = try XCTUnwrap(created.resolvedHlsURL(baseURL: base, apiKey: "tok en"))
        XCTAssertEqual(hls.path, "/emby/RightBack/OnDemand/abc123/live.m3u8")
        XCTAssertFalse(hls.absoluteString.contains("/emby/emby"))
        let items = URLComponents(url: hls, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "api_key" }?.value, "tok en")

        let stream = try XCTUnwrap(created.resolvedStreamURL(baseURL: base, apiKey: "abc"))
        XCTAssertEqual(stream.path, "/emby/RightBack/OnDemand/abc123/stream")
        XCTAssertTrue(stream.query?.contains("api_key=abc") == true)

        let m3u = try XCTUnwrap(created.resolvedM3uURL(baseURL: base, apiKey: "abc"))
        XCTAssertEqual(m3u.path, "/emby/RightBack/OnDemand/abc123/channels.m3u")
    }

    func testBaseURLAlreadyEndingWithEmbyDoesNotDoublePrefix() throws {
        let created = try sampleSession()
        let base = URL(string: "http://emby.local:9096/emby")!
        let hls = try XCTUnwrap(created.resolvedHlsURL(baseURL: base, apiKey: "k"))
        XCTAssertEqual(hls.path, "/emby/RightBack/OnDemand/abc123/live.m3u8")
        XCTAssertFalse(hls.absoluteString.contains("/emby/emby"))
    }

    func testPathAlreadyPrefixedWithEmbyIsPreserved() throws {
        let json = #"""
        {"SessionId":"s1","ItemId":"i1","Title":"T","PlannedDurationSeconds":10,"BreakCount":0,
         "StreamPath":"/emby/RightBack/OnDemand/s1/stream",
         "HlsPath":"/emby/RightBack/OnDemand/s1/live.m3u8",
         "M3uPath":"/emby/RightBack/OnDemand/s1/channels.m3u",
         "StatusPath":"/emby/RightBack/OnDemand/s1",
         "StopPath":"/emby/RightBack/OnDemand/s1/Stop"}
        """#
        let created = try decoder.decode(OnDemandSessionResponse.self, from: Data(json.utf8))
        let url = try XCTUnwrap(created.resolvedHlsURL(baseURL: URL(string: "http://emby.local:9096")!, apiKey: "k"))
        XCTAssertEqual(url.path, "/emby/RightBack/OnDemand/s1/live.m3u8")
        XCTAssertFalse(url.absoluteString.contains("/emby/emby"))
    }

    func testAbsoluteSameOriginURLWithoutEmbyIsRepaired() throws {
        let json = #"""
        {"SessionId":"s1","ItemId":"i1","Title":"T","PlannedDurationSeconds":10,"BreakCount":1,
         "StreamPath":"http://emby.local:9096/RightBack/OnDemand/s1/stream",
         "HlsPath":"http://emby.local:9096/RightBack/OnDemand/s1/live.m3u8",
         "M3uPath":"http://emby.local:9096/RightBack/OnDemand/s1/channels.m3u",
         "StatusPath":"/RightBack/OnDemand/s1","StopPath":"/RightBack/OnDemand/s1/Stop"}
        """#
        let created = try decoder.decode(OnDemandSessionResponse.self, from: Data(json.utf8))
        let url = try XCTUnwrap(created.resolvedHlsURL(baseURL: URL(string: "http://emby.local:9096")!, apiKey: "secret"))
        XCTAssertEqual(url.host, "emby.local")
        XCTAssertEqual(url.path, "/emby/RightBack/OnDemand/s1/live.m3u8")
        XCTAssertTrue(url.query?.contains("api_key=secret") == true)
    }

    func testForeignOriginAbsoluteURLIsRejected() throws {
        let json = #"""
        {"SessionId":"s1","ItemId":"i1","Title":"T","PlannedDurationSeconds":10,"BreakCount":1,
         "StreamPath":"https://evil.example/steal",
         "HlsPath":"https://evil.example/steal.m3u8",
         "M3uPath":"https://evil.example/steal.m3u",
         "StatusPath":"/RightBack/OnDemand/s1","StopPath":"/RightBack/OnDemand/s1/Stop"}
        """#
        let created = try decoder.decode(OnDemandSessionResponse.self, from: Data(json.utf8))
        XCTAssertNil(created.resolvedHlsURL(baseURL: URL(string: "http://emby.local:9096")!, apiKey: "secret"))
    }

    func testExistingApiKeyQueryIsPreserved() throws {
        let json = #"""
        {"SessionId":"s1","ItemId":"i1","Title":"T","PlannedDurationSeconds":10,"BreakCount":1,
         "StreamPath":"/RightBack/OnDemand/s1/stream?api_key=already",
         "HlsPath":"/RightBack/OnDemand/s1/live.m3u8?api_key=already",
         "M3uPath":"/RightBack/OnDemand/s1/channels.m3u?api_key=already",
         "StatusPath":"/RightBack/OnDemand/s1","StopPath":"/RightBack/OnDemand/s1/Stop"}
        """#
        let created = try decoder.decode(OnDemandSessionResponse.self, from: Data(json.utf8))
        let url = try XCTUnwrap(created.resolvedHlsURL(baseURL: URL(string: "http://emby.local:9096")!, apiKey: "new-key"))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name.lowercased() == "api_key" }.count, 1)
        XCTAssertEqual(items.first { $0.name == "api_key" }?.value, "already")
    }

    func testClientURLBuildersAttachSessionToken() throws {
        let created = try sampleSession()
        let client = RightBackClient(connection: connection, session: session)
        let hls = try XCTUnwrap(client.onDemandHlsURL(for: created))
        XCTAssertEqual(hls.path, "/emby/RightBack/OnDemand/abc123/live.m3u8")
        XCTAssertTrue(hls.query?.contains("api_key=mock-ondemand-token") == true)
        XCTAssertEqual(client.onDemandStreamURL(for: created)?.path, "/emby/RightBack/OnDemand/abc123/stream")
        XCTAssertEqual(client.onDemandM3uURL(for: created)?.path, "/emby/RightBack/OnDemand/abc123/channels.m3u")
        XCTAssertFalse(hls.absoluteString.contains("/emby/emby"))
    }

    // MARK: Client HTTP

    func testCreateOnDemandSessionPostsPascalCaseBody() async throws {
        let payload = sessionJSON
        let transport = OnDemandMockTransport { _ in HTTPResponseData(data: Data(payload.utf8), statusCode: 200) }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let created = try await client.createOnDemandSession(
            OnDemandSessionRequest(itemId: "movie-9", breakSeconds: 60)
        )
        XCTAssertEqual(created.sessionId, "abc123")

        let lastRequest = await transport.last()
        let request = try XCTUnwrap(lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/emby/RightBack/OnDemand/Sessions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "mock-ondemand-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["ItemId"] as? String, "movie-9")
        XCTAssertEqual(json["BreakSeconds"] as? Int, 60)
    }

    func testFetchAndStopOnDemandSessionUseExpectedPaths() async throws {
        let statusJSON = #"{"SessionId":"abc123","ItemId":"movie-9","Title":"Holiday Inn","CurrentSlice":"Content","PositionSeconds":3,"RemainingSeconds":9,"PlannedDurationSeconds":12,"Ended":false,"PauseAllowed":true,"IsInfiniteStream":true}"#
        let transport = OnDemandMockTransport { request in
            if request.httpMethod == "POST" {
                return HTTPResponseData(data: Data(#"{"stopped":true}"#.utf8), statusCode: 200)
            }
            return HTTPResponseData(data: Data(statusJSON.utf8), statusCode: 200)
        }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let status = try await client.fetchOnDemandSessionStatus(sessionId: "abc123")
        XCTAssertEqual(status.currentSlice, "Content")
        let lastStatusRequest = await transport.last()
        let statusRequest = try XCTUnwrap(lastStatusRequest)
        XCTAssertEqual(statusRequest.httpMethod, "GET")
        XCTAssertEqual(statusRequest.url?.path, "/emby/RightBack/OnDemand/abc123")

        try await client.stopOnDemandSession(sessionId: "abc123")
        let lastStopRequest = await transport.last()
        let stopRequest = try XCTUnwrap(lastStopRequest)
        XCTAssertEqual(stopRequest.httpMethod, "POST")
        XCTAssertEqual(stopRequest.url?.path, "/emby/RightBack/OnDemand/abc123/Stop")
        XCTAssertEqual(stopRequest.value(forHTTPHeaderField: "X-Emby-Token"), "mock-ondemand-token")
    }

    func testCreateOnDemandSessionSurfacesDisabled404() async {
        let transport = OnDemandMockTransport { _ in
            HTTPResponseData(data: Data(#"{"error":"On-demand broadcast is disabled."}"#.utf8), statusCode: 404)
        }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        do {
            _ = try await client.createOnDemandSession(OnDemandSessionRequest(itemId: "movie-9"))
            XCTFail("expected an error")
        } catch let EmbyClientError.httpStatus(code, _) {
            XCTAssertEqual(code, 404)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    // MARK: Holiday helper

    private func channel(
        name: String,
        group: String? = nil,
        sourceId: String? = nil,
        sourceName: String? = nil,
        tvgId: String? = nil,
        current: LineupProgram? = nil
    ) -> LineupChannel {
        LineupChannel(
            number: "101",
            name: name,
            group: group,
            tier: .custom,
            sourceId: sourceId,
            sourceName: sourceName,
            streamUrl: "http://emby.local:9096/emby/RightBack/LiveTv/stream/101",
            tvgId: tvgId,
            currentProgram: current
        )
    }

    func testHolidayChannelMatchesNameGroupSourceAndMetadata() {
        XCTAssertTrue(channel(name: "Christmas Classics").isHolidayChannel)
        XCTAssertTrue(channel(name: "Xmas Movies").isHolidayChannel)
        XCTAssertTrue(channel(name: "Holiday Classics").isHolidayChannel)
        XCTAssertTrue(channel(name: "Halloween Spooktacular").isHolidayChannel)
        XCTAssertTrue(channel(name: "Thanksgiving Day Parade").isHolidayChannel)
        XCTAssertTrue(channel(name: "Seasonal Favorites").isHolidayChannel)
        XCTAssertTrue(channel(name: "Santa's Workshop").isHolidayChannel)
        XCTAssertTrue(channel(name: "Yule Log").isHolidayChannel)
        XCTAssertTrue(channel(name: "Noel Night").isHolidayChannel)
        XCTAssertTrue(channel(name: "Winter Wonderland").isHolidayChannel)
        XCTAssertTrue(channel(name: "Classic TV", group: "Holiday").isHolidayChannel)
        XCTAssertTrue(channel(name: "Classic TV", sourceName: "Christmas Pack").isHolidayChannel)
        XCTAssertTrue(channel(name: "Classic TV", sourceId: "xmas-classics").isHolidayChannel)
        XCTAssertTrue(channel(name: "Classic TV", tvgId: "holiday.classics").isHolidayChannel)
        let program = LineupProgram(
            title: "A Charlie Brown Christmas",
            startUtc: Date(timeIntervalSince1970: 0),
            endUtc: Date(timeIntervalSince1970: 1800)
        )
        XCTAssertTrue(channel(name: "Classic TV", current: program).isHolidayChannel)
        XCTAssertTrue(channel(name: "CHRISTMAS CLASSICS").isHolidayChannel)
    }

    func testHolidayChannelNegativeCasesAndCustomTierUnchanged() throws {
        XCTAssertFalse(channel(name: "WCBS 2 (CBS)").isHolidayChannel)
        XCTAssertFalse(channel(name: "MTV").isHolidayChannel)
        XCTAssertFalse(channel(name: "Classic Movies").isHolidayChannel)
        XCTAssertFalse(channel(name: "WBRB Classic TV", group: "Custom").isHolidayChannel)
        XCTAssertFalse(channel(name: "News 4 New York").isHolidayChannel)

        let decoded = try JSONDecoder().decode(ChannelTier.self, from: Data(#""custom""#.utf8))
        XCTAssertEqual(decoded, .custom)
        let holiday = channel(name: "Holiday Classics")
        XCTAssertEqual(holiday.tier, .custom)
        XCTAssertTrue(holiday.isHolidayChannel)
        XCTAssertEqual(ChannelTier.parse("custom"), .custom)
        XCTAssertEqual(ChannelTier.parse("holiday"), nil)
    }
}
