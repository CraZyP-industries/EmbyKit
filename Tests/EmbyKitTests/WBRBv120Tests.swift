import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor CableMockTransport: HTTPTransport {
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

/// WBRB v1.2.0: four tiers (local / cable / custom / fast), CRT stream metadata, deep links and Classic Cable Presets.
final class WBRBv120Tests: XCTestCase {
    private let connection = ServerConnection(
        baseURL: URL(string: "http://emby.local:9096")!,
        clientName: "RightBack TV",
        deviceName: "Test Apple TV",
        deviceId: "test-tv-02",
        appVersion: "1.2.0"
    )
    private let session = AuthSession(accessToken: "mock-admin-token", userId: "u1", username: "Admin")

    // MARK: Tiers

    private func tier(_ raw: String) throws -> ChannelTier {
        try JSONDecoder().decode(ChannelTier.self, from: Data("\"\(raw)\"".utf8))
    }

    func testAllFourV120TiersDecode() throws {
        XCTAssertEqual(try tier("local"), .local)
        XCTAssertEqual(try tier("cable"), .cable)
        XCTAssertEqual(try tier("custom"), .custom)
        XCTAssertEqual(try tier("fast"), .fast)
        XCTAssertEqual(try tier("Cable"), .cable, "tier labels are case-insensitive")
    }

    func testLegacyWbrbTierMapsToCustomAndUnknownFallsBackToFast() throws {
        XCTAssertEqual(try tier("wbrb"), .custom)
        XCTAssertEqual(try tier("somethingNew"), .fast)
        XCTAssertEqual(try tier(""), .fast)
        XCTAssertEqual(ChannelTier.wbrb, .custom, "source-compatible alias for older call sites")
    }

    func testTierEncodingDisplayNamesAndCaseIterable() throws {
        XCTAssertEqual(ChannelTier.allCases, [.local, .cable, .custom, .fast])
        XCTAssertEqual(ChannelTier.allCases.map(\.displayName), ["Locals", "Cable", "Custom", "FAST"])
        let encoded = try JSONEncoder().encode(ChannelTier.allCases)
        XCTAssertEqual(String(data: encoded, encoding: .utf8), "[\"local\",\"cable\",\"custom\",\"fast\"]")
        XCTAssertTrue(ChannelTier.local.isWBRBManaged && ChannelTier.cable.isWBRBManaged && ChannelTier.custom.isWBRBManaged)
        XCTAssertFalse(ChannelTier.fast.isWBRBManaged)
    }

    func testLegacyTopShelfSnapshotWithWbrbTierStillDecodes() throws {
        let json = #"{"channelNumber":"101","channelName":"WBRB Classic TV","tier":"wbrb","deepLink":"wbrb://channel/101"}"#
        let item = try JSONDecoder().decode(TopShelfChannelItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.tier, .custom)
    }

    // MARK: CRT stream metadata

    private let lineupJSON = #"""
    {"GeneratedUtc":"2026-12-20T20:00:00Z","TotalChannels":3,"VirtualChannels":2,"ProxyChannels":1,"DuplicatesRemoved":0,"OfflineExcluded":0,"TruncatedByMaxChannels":false,
     "Channels":[
      {"Number":"2","Name":"WCBS 2 (CBS)","Tier":"local","SourceId":"wbrb","StreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/stream/wcbs-2",
       "HlsPath":"/RightBack/LiveTv/hls/wcbs-2/live.m3u8",
       "CrtStreamPath":"/RightBack/LiveTv/stream/wcbs-2?profile=crt",
       "CrtStreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/stream/wcbs-2?profile=crt","Health":"Online","IsLocal":true,"IsWbrbVirtual":true},
      {"Number":"33","Name":"MTV","Tier":"cable","SourceId":"wbrb","StreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/stream/mtv","Health":"Online","IsLocal":false,"IsWbrbVirtual":true},
      {"Number":"160","Name":"00s Replay","Tier":"fast","StreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/Proxy/x","Health":"Online","IsLocal":false,"IsWbrbVirtual":false}
     ]}
    """#

    func testCrtStreamFieldsDecodeAndAreOptional() throws {
        let lineup = try EmbyJSON.makeDecoder().decode(ClientLineupResponse.self, from: Data(lineupJSON.utf8))
        XCTAssertEqual(lineup.channels.map(\.tier), [.local, .cable, .fast])
        let wcbs = lineup.channels[0]
        XCTAssertEqual(wcbs.crtStreamPath, "/RightBack/LiveTv/stream/wcbs-2?profile=crt")
        XCTAssertEqual(wcbs.crtStreamUrl, "http://emby.local:9096/emby/RightBack/LiveTv/stream/wcbs-2?profile=crt")
        XCTAssertTrue(wcbs.advertisesCrtStream)
        XCTAssertTrue(wcbs.advertisesDirectHLS)
        XCTAssertNil(lineup.channels[1].crtStreamPath)
        XCTAssertNil(lineup.channels[1].crtStreamUrl)
        XCTAssertFalse(lineup.channels[1].advertisesCrtStream)
    }

    func testCrtFieldsRoundTripThroughCodable() throws {
        let original = try EmbyJSON.makeDecoder().decode(ClientLineupResponse.self, from: Data(lineupJSON.utf8)).channels[0]
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        XCTAssertEqual(json["CrtStreamPath"] as? String, original.crtStreamPath)
        XCTAssertEqual(json["CrtStreamUrl"] as? String, original.crtStreamUrl)
    }

    func testBlankCrtFieldsDoNotAdvertiseCrtStream() {
        let channel = LineupChannel(number: "9", name: "Blank", tier: .cable, streamUrl: "http://x/9", crtStreamPath: " ", crtStreamUrl: "")
        XCTAssertFalse(channel.advertisesCrtStream)
    }

    // MARK: Deep links

    func testGuideDeepLinkTiersForV120() {
        func parse(_ s: String) -> RightBackDeepLink? { RightBackDeepLink(string: s) }
        XCTAssertEqual(parse("rightbacktv://guide?tier=cable"), .guide(tier: .cable))
        XCTAssertEqual(parse("rightbacktv://guide?tier=custom"), .guide(tier: .custom))
        XCTAssertEqual(parse("rightbacktv://guide?tier=wbrb"), .guide(tier: .custom))
        XCTAssertEqual(parse("rightbacktv://guide?tier=virtual"), .guide(tier: .custom))
        XCTAssertEqual(parse("rightbacktv://guide?tier=locals"), .guide(tier: .local))
        XCTAssertEqual(parse("rightbacktv://guide?tier=fast"), .guide(tier: .fast))
        XCTAssertEqual(parse("rightbacktv://guide?tier=all"), .guide(tier: nil))
        XCTAssertEqual(parse("rightbacktv://guide?tier=bogus"), .guide(tier: nil))
        XCTAssertEqual(parse("rightbacktv://guide/CABLE"), .guide(tier: .cable))
        XCTAssertEqual(RightBackDeepLink.guide(tier: .cable).appURL?.absoluteString, "rightbacktv://guide?tier=cable")
        XCTAssertEqual(RightBackDeepLink.guide(tier: .custom).appURL?.absoluteString, "rightbacktv://guide?tier=custom")
    }

    // MARK: Top Shelf / EPG planning

    func testTopShelfLineupIncludesLocalsCableCustomBeforeFast() {
        func ch(_ n: String, _ t: ChannelTier) -> LineupChannel {
            LineupChannel(number: n, name: "Ch \(n)", tier: t, streamUrl: "http://x/\(n)")
        }
        let lineup = [ch("160", .fast), ch("101", .custom), ch("33", .cable), ch("2", .local)]
        let items = TopShelfSnapshot.channelItems(from: lineup, limit: 4)
        XCTAssertEqual(items.map(\.channelNumber), ["2", "33", "101", "160"])
        XCTAssertEqual(items.map(\.tier), [.local, .cable, .custom, .fast])
    }

    func testEPGPriorityPlannerTreatsCableAsPriority() {
        func ch(_ n: String, _ t: ChannelTier) -> LineupChannel {
            LineupChannel(number: n, name: "Ch \(n)", tier: t, streamUrl: "http://x/\(n)")
        }
        let channels = [ch("160", .fast), ch("161", .fast), ch("33", .cable), ch("2", .local), ch("101", .custom)]
        let planned = EPGPriorityPlanner.initialChannels(from: channels, fastLimit: 1)
        XCTAssertEqual(planned.map(\.number), ["33", "2", "101", "160"])
    }

    // MARK: Cable presets: modes and GET

    func testCablePresetModeRawValuesAndTolerantDecoding() throws {
        XCTAssertEqual(CablePresetMode.allCases.map(\.rawValue), ["digital", "classic-cable", "crt-uhf"])
        XCTAssertEqual(CablePresetMode.allCases.map(\.displayName), ["Digital", "Classic Cable", "CRT / UHF"])
        let decoded = try JSONDecoder().decode([CablePresetMode].self, from: Data(#"["classic-cable","CRT-UHF","weird"]"#.utf8))
        XCTAssertEqual(decoded, [.classicCable, .crtUHF, .digital])
    }

    private let liveClassicCableJSON = #"""
    {"ZipCode":"12590","DmaCode":501,"MarketName":"New York, NY","Mode":"classic-cable","MarketLocalNumbers":["2","4","5","7","9","11","13"],"ReservedNumbers":["2","4","5","7","9","11","13","2","4","5","7","9","11","13","101","102"],"Notes":[],"Presets":[{"Id":"mtv","Name":"MTV","Description":"Music TV: music videos, concerts and music shows.","Tier":"cable","ContentType":"Episode","StationAlias":"mtv","DefaultDecade":"1990","BreakTargetSeconds":60,"IncludeGenres":["Music","Musical","Concert"],"IncludeTags":[],"DefaultDigitalNumber":201,"DefaultClassicCableNumber":33,"SuggestedNumber":"33","Shifted":false,"Enabled":false},{"Id":"vh1","Name":"VH1","Description":"Pop culture and music-era shows.","Tier":"cable","ContentType":"Episode","StationAlias":"vh1","DefaultDecade":"1990","BreakTargetSeconds":60,"IncludeGenres":["Music","Musical","Reality"],"IncludeTags":[],"DefaultDigitalNumber":202,"DefaultClassicCableNumber":50,"SuggestedNumber":"50","Shifted":false,"Enabled":false},{"Id":"nickelodeon","Name":"Nickelodeon","Description":"Kids and family cartoons and live-action shows.","Tier":"cable","ContentType":"Episode","StationAlias":"nickelodeon","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Animation","Children","Kids","Family"],"IncludeTags":[],"DefaultDigitalNumber":203,"DefaultClassicCableNumber":25,"SuggestedNumber":"25","Shifted":false,"Enabled":false},{"Id":"cartoon-network","Name":"Cartoon Network","Description":"Cartoons all day.","Tier":"cable","ContentType":"Episode","StationAlias":"cartoon_network","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Animation","Anime"],"IncludeTags":[],"DefaultDigitalNumber":204,"DefaultClassicCableNumber":42,"SuggestedNumber":"42","Shifted":false,"Enabled":false},{"Id":"disney-channel","Name":"Disney Channel","Description":"Family and kids shows.","Tier":"cable","ContentType":"Episode","StationAlias":"disney_channel","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Family","Children","Kids","Animation"],"IncludeTags":[],"DefaultDigitalNumber":205,"DefaultClassicCableNumber":52,"SuggestedNumber":"52","Shifted":false,"Enabled":false},{"Id":"comedy-central","Name":"Comedy Central","Description":"Sitcoms and comedy.","Tier":"cable","ContentType":"Episode","StationAlias":"comedy_central","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Comedy","Sitcom"],"IncludeTags":[],"DefaultDigitalNumber":206,"DefaultClassicCableNumber":40,"SuggestedNumber":"40","Shifted":false,"Enabled":false},{"Id":"usa-network","Name":"USA Network","Description":"Drama, crime and mystery series.","Tier":"cable","ContentType":"Episode","StationAlias":"usa_network","DefaultDecade":"1990","BreakTargetSeconds":120,"IncludeGenres":["Drama","Crime","Mystery"],"IncludeTags":[],"DefaultDigitalNumber":207,"DefaultClassicCableNumber":30,"SuggestedNumber":"30","Shifted":false,"Enabled":false},{"Id":"tnt","Name":"TNT","Description":"Drama, action and crime series and movies.","Tier":"cable","ContentType":"Mixed","StationAlias":"tnt","DefaultDecade":"1990","BreakTargetSeconds":120,"IncludeGenres":["Drama","Action","Crime","Adventure"],"IncludeTags":[],"DefaultDigitalNumber":208,"DefaultClassicCableNumber":36,"SuggestedNumber":"36","Shifted":false,"Enabled":false},{"Id":"tbs","Name":"TBS","Description":"Comedy series and movies.","Tier":"cable","ContentType":"Mixed","StationAlias":"tbs","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Comedy","Sitcom","Family"],"IncludeTags":[],"DefaultDigitalNumber":209,"DefaultClassicCableNumber":35,"SuggestedNumber":"35","Shifted":false,"Enabled":false},{"Id":"syfy","Name":"Sci-Fi (Syfy)","Description":"Science fiction, fantasy and horror.","Tier":"cable","ContentType":"Mixed","StationAlias":"syfy","DefaultDecade":"1990","BreakTargetSeconds":90,"IncludeGenres":["Science Fiction","Sci-Fi","Sci-Fi & Fantasy","Fantasy","Horror"],"IncludeTags":[],"DefaultDigitalNumber":210,"DefaultClassicCableNumber":45,"SuggestedNumber":"45","Shifted":false,"Enabled":false},{"Id":"discovery","Name":"Discovery Channel","Description":"Documentaries, nature and science.","Tier":"cable","ContentType":"Episode","StationAlias":"discovery","DefaultDecade":"1990","BreakTargetSeconds":120,"IncludeGenres":["Documentary","Nature","Science","History","Reality"],"IncludeTags":[],"DefaultDigitalNumber":211,"DefaultClassicCableNumber":48,"SuggestedNumber":"48","Shifted":false,"Enabled":false},{"Id":"classic-movies","Name":"Classic Movies","Description":"Classic movies, HBO-style. Movies only.","Tier":"cable","ContentType":"Movie","StationAlias":"hbo","DefaultDecade":"1980","BreakTargetSeconds":150,"IncludeGenres":["Drama","Comedy","Action","Thriller","Romance"],"IncludeTags":[],"DefaultDigitalNumber":212,"DefaultClassicCableNumber":55,"SuggestedNumber":"55","Shifted":false,"Enabled":false},{"Id":"classic-sports","Name":"Classic Sports","Description":"Sports and sports documentaries, ESPN-style.","Tier":"cable","ContentType":"Mixed","StationAlias":"espn","DefaultDecade":"1980","BreakTargetSeconds":120,"IncludeGenres":["Sport","Sports","Documentary"],"IncludeTags":[],"DefaultDigitalNumber":213,"DefaultClassicCableNumber":58,"SuggestedNumber":"58","Shifted":false,"Enabled":false},{"Id":"tv-land","Name":"TV Land / Nick at Nite","Description":"Classic sitcoms and family TV.","Tier":"cable","ContentType":"Episode","StationAlias":"tv_land","DefaultDecade":"1980","BreakTargetSeconds":90,"IncludeGenres":["Comedy","Sitcom","Family"],"IncludeTags":[],"DefaultDigitalNumber":214,"DefaultClassicCableNumber":60,"SuggestedNumber":"60","Shifted":false,"Enabled":false}]}
    """#

    func testDecodesLiveV120ClassicCablePresetsPayload() throws {
        let response = try EmbyJSON.makeDecoder().decode(CablePresetsResponse.self, from: Data(liveClassicCableJSON.utf8))
        XCTAssertEqual(response.zipCode, "12590")
        XCTAssertEqual(response.dmaCode, 501)
        XCTAssertEqual(response.marketName, "New York, NY")
        XCTAssertEqual(response.mode, .classicCable)
        XCTAssertEqual(response.marketLocalNumbers, ["2", "4", "5", "7", "9", "11", "13"])
        XCTAssertTrue(response.reservedNumbers.contains("101"))
        XCTAssertEqual(response.presets.count, 14)
        XCTAssertTrue(response.presets.allSatisfy { $0.tier == .cable })
        let mtv = try XCTUnwrap(response.presets.first)
        XCTAssertEqual(mtv.id, "mtv")
        XCTAssertEqual(mtv.name, "MTV")
        XCTAssertEqual(mtv.contentType, "Episode")
        XCTAssertEqual(mtv.stationAlias, "mtv")
        XCTAssertEqual(mtv.defaultDecade, "1990")
        XCTAssertEqual(mtv.breakTargetSeconds, 60)
        XCTAssertEqual(mtv.includeGenres, ["Music", "Musical", "Concert"])
        XCTAssertEqual(mtv.defaultDigitalNumber, 201)
        XCTAssertEqual(mtv.defaultClassicCableNumber, 33)
        XCTAssertEqual(mtv.suggestedNumber, "33")
        XCTAssertFalse(mtv.shifted)
        XCTAssertFalse(mtv.enabled)
        XCTAssertNil(mtv.note)
        XCTAssertNil(mtv.currentNumber)
        XCTAssertEqual(Set(response.presets.map(\.id)).count, 14)
    }

    func testDecodesShiftedEnabledPresetWithNoteAndCurrentNumber() throws {
        let json = #"""
        {"ZipCode":"12590","DmaCode":501,"MarketName":"New York, NY","Mode":"crt-uhf","Presets":[
          {"Id":"tbs","Name":"TBS","Description":"Sitcoms","Tier":"cable","ContentType":"Mixed","SuggestedNumber":"31",
           "DefaultDigitalNumber":209,"DefaultClassicCableNumber":35,"Shifted":true,"Note":"Moved off 30","Enabled":true,"CurrentNumber":"31"}]}
        """#
        let response = try EmbyJSON.makeDecoder().decode(CablePresetsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.mode, .crtUHF)
        XCTAssertEqual(response.marketLocalNumbers, [])
        let tbs = try XCTUnwrap(response.presets.first)
        XCTAssertTrue(tbs.shifted)
        XCTAssertTrue(tbs.enabled)
        XCTAssertEqual(tbs.note, "Moved off 30")
        XCTAssertEqual(tbs.currentNumber, "31")
    }

    func testFetchCablePresetsBuildsReadOnlyGETRequest() async throws {
        let liveJSON = liveClassicCableJSON
        let transport = CableMockTransport { _ in HTTPResponseData(data: Data(liveJSON.utf8), statusCode: 200) }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let response = try await client.fetchCablePresets(zip: "12590", mode: .classicCable)
        XCTAssertEqual(response.presets.count, 14)

        let lastRequest = await transport.last()
        let request = try XCTUnwrap(lastRequest)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/emby/RightBack/LiveTv/CablePresets")
        let items = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "zip" }?.value, "12590")
        XCTAssertEqual(items.first { $0.name == "mode" }?.value, "classic-cable")
        XCTAssertNil(items.first { $0.name == "dma" })
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "mock-admin-token")
        XCTAssertNil(request.httpBody)
    }

    func testFetchCablePresetsOmitsBlankZipAndSendsDma() async throws {
        let transport = CableMockTransport { _ in HTTPResponseData(data: Data(#"{"Presets":[]}"#.utf8), statusCode: 200) }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let response = try await client.fetchCablePresets(zip: "  ", mode: .crtUHF, dma: 501)
        XCTAssertTrue(response.presets.isEmpty)
        let query = await transport.last()?.url?.query ?? ""
        XCTAssertFalse(query.contains("zip="))
        XCTAssertTrue(query.contains("dma=501"))
        XCTAssertTrue(query.contains("mode=crt-uhf"))
    }

    func testFetchCablePresetsSurfacesHTTPErrors() async {
        let transport = CableMockTransport { _ in HTTPResponseData(data: Data("forbidden".utf8), statusCode: 403) }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        do {
            _ = try await client.fetchCablePresets(zip: "12590")
            XCTFail("expected an error")
        } catch let EmbyClientError.httpStatus(code, _) {
            XCTAssertEqual(code, 403)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    // MARK: Cable presets: POST Apply (mock transport only - never sent to a live server in tests)

    func testApplyRequestEncodesServerFieldNamesAndOmitsNils() throws {
        let request = CablePresetsApplyRequest(
            zip: "12590", mode: .classicCable, presetIds: ["mtv", "nickelodeon"],
            customNumbers: ["mtv": "34"], removeUnselected: false, fallbackToAllWhenEmpty: true
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(json["Zip"] as? String, "12590")
        XCTAssertEqual(json["Mode"] as? String, "classic-cable")
        XCTAssertEqual(json["PresetIds"] as? [String], ["mtv", "nickelodeon"])
        XCTAssertEqual(json["CustomNumbers"] as? [String: String], ["mtv": "34"])
        XCTAssertEqual(json["RemoveUnselected"] as? Bool, false)
        XCTAssertEqual(json["FallbackToAllWhenEmpty"] as? Bool, true)
        XCTAssertNil(json["Dma"])

        let minimal = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            CablePresetsApplyRequest(presetIds: ["tnt"])
        )) as? [String: Any])
        XCTAssertEqual(Set(minimal.keys), ["Mode", "PresetIds"])
        XCTAssertEqual(minimal["Mode"] as? String, "digital")
    }

    func testApplyCablePresetsPostsJSONBodyAndDecodesResponse() async throws {
        let responseJSON = #"""
        {"Mode":"classic-cable","MarketName":"New York, NY","DmaCode":501,
         "Assignments":[{"Id":"mtv","Name":"MTV","Number":"33","PreferredNumber":"33","Shifted":false,"IsCustom":false}],
         "AddedIds":["mtv"],"UpdatedIds":[],"RemovedIds":[],"SkippedIds":["vh1"],"Notes":["ok"],"LiveTvChannelsJson":"[]","TotalChannels":12}
        """#
        let transport = CableMockTransport { _ in HTTPResponseData(data: Data(responseJSON.utf8), statusCode: 200) }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let result = try await client.applyCablePresets(zip: "12590", mode: .classicCable, presetIds: ["mtv"])

        let lastRequest = await transport.last()
        let request = try XCTUnwrap(lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/emby/RightBack/LiveTv/CablePresets/Apply")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "mock-admin-token")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["PresetIds"] as? [String], ["mtv"])
        XCTAssertEqual(json["Mode"] as? String, "classic-cable")
        XCTAssertEqual(json["Zip"] as? String, "12590")

        XCTAssertEqual(result.mode, .classicCable)
        XCTAssertEqual(result.addedIds, ["mtv"])
        XCTAssertEqual(result.skippedIds, ["vh1"])
        XCTAssertEqual(result.totalChannels, 12)
        XCTAssertEqual(result.assignments.first?.number, "33")
        let all = await transport.requests
        XCTAssertEqual(all.count, 1)
    }
}
