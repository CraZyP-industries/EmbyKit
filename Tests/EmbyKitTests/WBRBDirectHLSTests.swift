import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

/// Covers the WBRB v1.1.1 native HLS contract (HlsPath / HlsUrl), URL construction, token safety and fallback.
final class WBRBDirectHLSTests: XCTestCase {
    private let base = URL(string: "http://emby.local:9096")!
    private let token = "test-token"

    /// Mirrors the real v1.1.1 lineup entries (synthetic host and no secrets).
    private static let lineupJSON = """
    {"GeneratedUtc":"2026-12-20T22:00:00.0000000Z","TotalChannels":3,"VirtualChannels":2,"ProxyChannels":1,
     "Channels":[
      {"Number":"2","Name":"WCBS 2 (CBS)","Tier":"local","SourceId":"wbrb","Health":"Online","IsLocal":true,"IsWbrbVirtual":true,
       "StreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/stream/wcbs-2",
       "HlsPath":"/RightBack/LiveTv/hls/wcbs-2/live.m3u8",
       "HlsUrl":"http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8"},
      {"Number":"101","Name":"WBRB Classic TV","Tier":"wbrb","Health":"Online","IsLocal":false,"IsWbrbVirtual":true,
       "StreamUrl":"http://emby.local:9096/emby/RightBack/LiveTv/stream/classic-tv",
       "HlsPath":"/RightBack/LiveTv/hls/classic-tv/live.m3u8",
       "HlsUrl":"http://emby.local:9096/emby/RightBack/LiveTv/hls/classic-tv/live.m3u8"},
      {"Number":"530","Name":"BET Classics","Tier":"fast","Health":"Unknown","IsLocal":false,"IsWbrbVirtual":false,"StreamUrl":"https://cdn.example.com/bet.m3u8"}
     ]}
    """

    private func decodeLineup() throws -> [LineupChannel] {
        try EmbyJSON.makeDecoder().decode(ClientLineupResponse.self, from: Data(Self.lineupJSON.utf8)).channels
    }

    // MARK: Decoding

    func testLineupDecodesHlsPathAndHlsUrl() throws {
        let channels = try decodeLineup()
        XCTAssertEqual(channels[0].hlsPath, "/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
        XCTAssertEqual(channels[0].hlsUrl, "http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
        XCTAssertEqual(channels[1].hlsPath, "/RightBack/LiveTv/hls/classic-tv/live.m3u8")
        XCTAssertTrue(channels[0].advertisesDirectHLS)
        XCTAssertTrue(channels[1].advertisesDirectHLS)
    }

    func testFastChannelWithoutHlsFieldsDecodesAsNil() throws {
        let fast = try decodeLineup()[2]
        XCTAssertNil(fast.hlsPath)
        XCTAssertNil(fast.hlsUrl)
        XCTAssertFalse(fast.advertisesDirectHLS)
    }

    func testHlsFieldsRoundTripThroughCodable() throws {
        let original = try decodeLineup()[0]
        let data = try JSONEncoder().encode(original)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["HlsPath"] as? String, original.hlsPath)
        XCTAssertEqual(json["HlsUrl"] as? String, original.hlsUrl)
    }

    func testCustomAndUnknownTiersDecodeInsteadOfBreakingTheLineup() throws {
        func tier(_ raw: String) throws -> ChannelTier {
            try JSONDecoder().decode(ChannelTier.self, from: Data("\"\(raw)\"".utf8))
        }
        XCTAssertEqual(try tier("custom"), .custom, "WBRB v1.1.1+ labels channels 101/102 as custom")
        XCTAssertEqual(try tier("wbrb"), .custom, "legacy wbrb label")
        XCTAssertEqual(try tier("local"), .local)
        XCTAssertEqual(try tier("fast"), .fast)
        XCTAssertEqual(try tier("somethingNew"), .fast)
        let encoded = try JSONEncoder().encode([ChannelTier.custom])
        XCTAssertEqual(String(data: encoded, encoding: .utf8), "[\"custom\"]")
    }

    func testBlankHlsFieldsDoNotAdvertiseDirectHLS() {
        let channel = LineupChannel(number: "9", name: "Blank", tier: .wbrb, streamUrl: "http://emby.local:9096/x",
                                    hlsPath: "  ", hlsUrl: "")
        XCTAssertFalse(channel.advertisesDirectHLS)
    }

    // MARK: URL construction

    func testHlsUrlOnSameOriginIsUsedAndTokenAppended() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8",
            hlsUrl: "http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8", apiKey: token))
        XCTAssertEqual(url.absoluteString, "http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8?api_key=test-token")
    }

    func testHlsPathAloneGetsExactlyOneEmbyPrefix() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/classic-tv/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(url.path, "/emby/RightBack/LiveTv/hls/classic-tv/live.m3u8")
    }

    func testHlsPathWithoutLeadingSlashIsNormalized() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "RightBack/LiveTv/hls/classic-tv/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(url.path, "/emby/RightBack/LiveTv/hls/classic-tv/live.m3u8")
    }

    func testHlsPathAlreadyContainingEmbyIsNotDuplicated() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(url.path, "/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
    }

    func testBaseURLEndingInEmbyDoesNotDuplicateEmby() throws {
        let embyBase = URL(string: "https://media.example.com/emby")!
        let fromPath = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: embyBase, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(fromPath.path, "/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
        let fromEmbyPath = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: embyBase, hlsPath: "/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(fromEmbyPath.path, "/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
        XCTAssertEqual(fromEmbyPath.host, "media.example.com")
    }

    func testReverseProxySubpathBaseKeepsPrefixAndAddsEmby() throws {
        let proxied = URL(string: "https://media.example.com/media")!
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: proxied, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil, apiKey: token))
        XCTAssertEqual(url.path, "/media/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8")
    }

    func testExistingQueryIsPreservedAndTokenAppendedOnce() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8?profile=low", hlsUrl: nil, apiKey: token))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "profile" }?.value, "low")
        XCTAssertEqual(items.filter { $0.name == "api_key" }.map(\.value), ["test-token"])
    }

    func testExistingApiKeyIsNeverDuplicated() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: nil,
            hlsUrl: "http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8?api_key=already", apiKey: token))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name.lowercased() == "api_key" }.count, 1)
        XCTAssertEqual(items.first { $0.name == "api_key" }?.value, "already")
    }

    func testEmptyApiKeyParameterIsReplaced() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8?api_key=", hlsUrl: nil, apiKey: token))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name == "api_key" }.map(\.value), ["test-token"])
    }

    func testTokenIsPercentEncodedSafely() throws {
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil, apiKey: "a b&c=d"))
        XCTAssertFalse(url.absoluteString.contains("a b&c=d"))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.value, "a b&c=d")
    }

    func testForeignHostHlsUrlIsNeverSentTheToken() throws {
        XCTAssertNil(WBRBDirectHLS.url(
            baseURL: base, hlsPath: nil, hlsUrl: "http://evil.example.net:9096/emby/RightBack/LiveTv/hls/x/live.m3u8", apiKey: token))
        // With a path available, the path is joined onto OUR base URL instead of trusting the foreign host.
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: base, hlsPath: "/RightBack/LiveTv/hls/x/live.m3u8",
            hlsUrl: "http://evil.example.net:9096/emby/RightBack/LiveTv/hls/x/live.m3u8", apiKey: token))
        XCTAssertEqual(url.host, "emby.local")
    }

    func testSchemeDowngradeHlsUrlIsRejectedInFavourOfHlsPath() throws {
        let secure = URL(string: "https://emby.local:9096")!
        let url = try XCTUnwrap(WBRBDirectHLS.url(
            baseURL: secure, hlsPath: "/RightBack/LiveTv/hls/x/live.m3u8",
            hlsUrl: "http://emby.local:9096/emby/RightBack/LiveTv/hls/x/live.m3u8", apiKey: token))
        XCTAssertEqual(url.scheme, "https")
    }

    func testNoTokenOrNoFieldsYieldsNil() {
        XCTAssertNil(WBRBDirectHLS.url(baseURL: base, hlsPath: "/RightBack/LiveTv/hls/x/live.m3u8", hlsUrl: nil, apiKey: nil))
        XCTAssertNil(WBRBDirectHLS.url(baseURL: base, hlsPath: "/RightBack/LiveTv/hls/x/live.m3u8", hlsUrl: nil, apiKey: ""))
        XCTAssertNil(WBRBDirectHLS.url(baseURL: base, hlsPath: nil, hlsUrl: nil, apiKey: token))
        XCTAssertNil(WBRBDirectHLS.url(baseURL: base, hlsPath: " ", hlsUrl: "", apiKey: token))
    }

    // MARK: Resolution & fallback

    private func client(session: AuthSession?, transport: HTTPTransport = ForbiddenTransport()) -> EmbyClient {
        EmbyClient(connection: ServerConnection(baseURL: base), session: session, transport: transport)
    }

    private let authed = AuthSession(accessToken: "test-token", userId: "user-1", username: "tester")

    private static func playlist(sequence: Int, segments: Int) -> String {
        var lines = ["#EXTM3U", "#EXT-X-VERSION:6", "#EXT-X-TARGETDURATION:2", "#EXT-X-MEDIA-SEQUENCE:\(sequence)",
                     "#EXT-X-INDEPENDENT-SEGMENTS"]
        for i in 0..<segments {
            lines.append("#EXTINF:2.002000,")
            lines.append(String(format: "seg_%05d.ts?api_key=test-token", sequence + i))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func testResolveUsesDirectHLSWithOnlyAPlaylistCheckAndNoPlaybackInfo() async throws {
        let transport = ScriptedTransport { _ in HTTPResponseData(data: Data(Self.playlist(sequence: 8, segments: 6).utf8), statusCode: 200) }
        let emby = client(session: authed, transport: transport)
        let channel = try decodeLineup()[0]
        let resolved = await emby.resolveLiveStream(
            lineupStreamURL: URL(string: channel.streamUrl)!, embyChannelId: nil,
            hlsPath: channel.hlsPath, hlsUrl: channel.hlsUrl)
        XCTAssertEqual(resolved.kind, .wbrbDirectHLS)
        XCTAssertTrue(resolved.isDirectWBRBHLS)
        XCTAssertEqual(resolved.url.absoluteString, "http://emby.local:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8?api_key=test-token")
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1, "one playlist check, no PlaybackInfo / ffprobe round trip")
        XCTAssertFalse(requests[0].url?.path.contains("PlaybackInfo") ?? true)
    }

    func testColdPlaylistIsWaitedOutUntilAVPlayerCanClassifyIt() async throws {
        let transport = ScriptedTransport { index in
            let segments = min(index + 1, 3) // 1, 2, 3 segments, all at MEDIA-SEQUENCE 0
            return HTTPResponseData(data: Data(Self.playlist(sequence: 0, segments: segments).utf8), statusCode: 200)
        }
        let emby = client(session: authed, transport: transport)
        let url = try XCTUnwrap(emby.directWBRBHLSURL(hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil))
        let ok = await emby.awaitPlayableDirectHLS(url: url, timeout: 30, pollInterval: .milliseconds(1))
        XCTAssertTrue(ok)
        let count = await transport.requests.count
        XCTAssertEqual(count, 3)
    }

    func testSlidingWindowIsPlayableImmediately() async throws {
        let transport = ScriptedTransport { _ in HTTPResponseData(data: Data(Self.playlist(sequence: 5, segments: 1).utf8), statusCode: 200) }
        let emby = client(session: authed, transport: transport)
        let url = try XCTUnwrap(emby.directWBRBHLSURL(hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil))
        let ok = await emby.awaitPlayableDirectHLS(url: url, timeout: 30, pollInterval: .milliseconds(1))
        XCTAssertTrue(ok)
        let count = await transport.requests.count
        XCTAssertEqual(count, 1)
    }

    func testPlaylistThatNeverBecomesPlayableTimesOutSoCallersFallBack() async throws {
        let transport = ScriptedTransport { _ in HTTPResponseData(data: Data(Self.playlist(sequence: 0, segments: 1).utf8), statusCode: 200) }
        let emby = client(session: authed, transport: transport)
        let url = try XCTUnwrap(emby.directWBRBHLSURL(hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil))
        let ok = await emby.awaitPlayableDirectHLS(url: url, timeout: 0.5, pollInterval: .milliseconds(1))
        XCTAssertFalse(ok)
    }

    func testDirectPlaylistSendsTokenHeaderAndAPIKey() async throws {
        let transport = ScriptedTransport { _ in HTTPResponseData(data: Data(Self.playlist(sequence: 8, segments: 6).utf8), statusCode: 200) }
        let emby = client(session: authed, transport: transport)
        let url = try XCTUnwrap(emby.directWBRBHLSURL(hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil))
        _ = await emby.awaitPlayableDirectHLS(url: url, timeout: 5, pollInterval: .milliseconds(1))
        let recorded = await transport.requests
        let request = try XCTUnwrap(recorded.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "test-token")
        XCTAssertTrue(request.url?.absoluteString.contains("api_key=test-token") == true)
    }

    func testRejectedDirectPlaylistFallsBackToPlaybackInfo() async throws {
        let transport = ScriptedTransport { _ in HTTPResponseData(data: Data("Unauthorized".utf8), statusCode: 401) }
        let emby = client(session: authed, transport: transport)
        let channel = try decodeLineup()[0]
        let resolved = await emby.resolveLiveStream(
            lineupStreamURL: URL(string: channel.streamUrl)!, embyChannelId: "55",
            hlsPath: channel.hlsPath, hlsUrl: channel.hlsUrl)
        XCTAssertFalse(resolved.isDirectWBRBHLS)
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 2, "failed playlist check, then Emby PlaybackInfo")
        XCTAssertTrue(requests[1].url?.path.hasSuffix("/PlaybackInfo") == true)
    }

    // MARK: Playlist snapshot

    func testPlaylistSnapshotParsing() throws {
        let cold = try XCTUnwrap(HLSPlaylistSnapshot.parse(Self.playlist(sequence: 0, segments: 2)))
        XCTAssertEqual(cold, HLSPlaylistSnapshot(mediaSequence: 0, segmentCount: 2, isEnded: false, hasPlaylistType: false))
        XCTAssertFalse(cold.isPlayable(minSegments: 3))
        let warm = try XCTUnwrap(HLSPlaylistSnapshot.parse(Self.playlist(sequence: 8, segments: 6)))
        XCTAssertTrue(warm.isPlayable(minSegments: 3))
        let vod = try XCTUnwrap(HLSPlaylistSnapshot.parse("#EXTM3U\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n"))
        XCTAssertTrue(vod.isPlayable(minSegments: 3))
        XCTAssertNil(HLSPlaylistSnapshot.parse("<html>not a playlist</html>"))
    }

    func testResolveFallsBackToPlaybackInfoWhenHlsFieldsAbsent() async {
        let transport = ForbiddenTransport(fallbackBody: "{}")
        let emby = client(session: authed, transport: transport)
        let stream = URL(string: "http://emby.local:9096/emby/RightBack/LiveTv/stream/classic-tv")!
        let resolved = await emby.resolveLiveStream(lineupStreamURL: stream, embyChannelId: "100", hlsPath: nil, hlsUrl: nil)
        XCTAssertFalse(resolved.isDirectWBRBHLS)
        XCTAssertEqual(resolved.kind, .transportStreamFallback)
        let count = await transport.count
        XCTAssertEqual(count, 1, "should have asked Emby PlaybackInfo")
    }

    func testPreferDirectHLSFalseForcesPlaybackInfoPath() async throws {
        let transport = ForbiddenTransport(fallbackBody: "{}")
        let emby = client(session: authed, transport: transport)
        let channel = try decodeLineup()[1]
        let resolved = await emby.resolveLiveStream(
            lineupStreamURL: URL(string: channel.streamUrl)!, embyChannelId: "55",
            hlsPath: channel.hlsPath, hlsUrl: channel.hlsUrl, preferDirectHLS: false)
        XCTAssertFalse(resolved.isDirectWBRBHLS)
        let count = await transport.count
        XCTAssertEqual(count, 1)
    }

    func testFastChannelsStayDirectThirdPartyAndNeverTouchEmby() async {
        let transport = ForbiddenTransport()
        let emby = client(session: authed, transport: transport)
        let url = URL(string: "https://cdn.example.com/bet.m3u8")!
        let resolved = await emby.resolveLiveStream(lineupStreamURL: url, embyChannelId: "9", hlsPath: nil, hlsUrl: nil)
        XCTAssertEqual(resolved, LiveStreamResolution(url: url, kind: .direct))
        XCTAssertFalse(resolved.isDirectWBRBHLS)
        let count = await transport.count
        XCTAssertEqual(count, 0)
    }

    func testNoSessionNeverBuildsAnUnauthenticatedDirectURL() async {
        let emby = client(session: nil)
        XCTAssertNil(emby.directWBRBHLSURL(hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil))
        let stream = URL(string: "http://emby.local:9096/emby/RightBack/LiveTv/stream/wcbs-2")!
        let resolved = await emby.resolveLiveStream(
            lineupStreamURL: stream, embyChannelId: nil, hlsPath: "/RightBack/LiveTv/hls/wcbs-2/live.m3u8", hlsUrl: nil)
        XCTAssertFalse(resolved.isDirectWBRBHLS)
    }
}

/// Transport that counts requests and answers with a harmless 404 / fixed body.
private actor ForbiddenTransport: HTTPTransport {
    private(set) var count = 0
    private let fallbackBody: String

    init(fallbackBody: String = "") { self.fallbackBody = fallbackBody }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        count += 1
        return HTTPResponseData(data: Data(fallbackBody.utf8), statusCode: fallbackBody.isEmpty ? 404 : 200)
    }
}

/// Transport whose response is computed from the zero-based request index; records every request.
private actor ScriptedTransport: HTTPTransport {
    typealias Handler = @Sendable (Int) -> HTTPResponseData
    private(set) var requests: [URLRequest] = []
    private let handler: Handler

    init(handler: @escaping Handler) { self.handler = handler }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return handler(requests.count - 1)
    }
}
