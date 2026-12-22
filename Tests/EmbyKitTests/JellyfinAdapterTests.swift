import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

/// Records every request and answers from a closure. No network is ever touched.
private actor JFTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest) -> HTTPResponseData
    private(set) var requests: [URLRequest] = []

    init(_ handler: @escaping @Sendable (URLRequest) -> HTTPResponseData) { self.handler = handler }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return handler(request)
    }

    func paths() -> [String] { requests.compactMap { $0.url?.path } }
    func last() -> URLRequest? { requests.last }
}

private func json(_ text: String, status: Int = 200) -> HTTPResponseData {
    HTTPResponseData(data: Data(text.utf8), statusCode: status)
}

private enum JF {
    static let publicInfo = #"{"LocalAddress":"http://jf.local:8096","ServerName":"Den Jellyfin","Version":"10.10.3","ProductName":"Jellyfin Server","Id":"srv-jf","StartupWizardCompleted":true}"#
    static let auth = #"{"User":{"Name":"paul","ServerId":"srv-jf","Id":"user-jf","HasPassword":true},"AccessToken":"jf-token-1","ServerId":"srv-jf"}"#
    static let items = #"{"Items":[{"Id":"m1","Name":"Movie One","Type":"Movie"}],"TotalRecordCount":1}"#
    static let channels = #"{"Items":[{"Id":"ch1","Name":"News 4","Number":"4","ChannelType":"TV","ImageTags":{"Primary":"t1"}}],"TotalRecordCount":1}"#
    static let programs = #"{"Items":[{"Id":"p1","ChannelId":"ch1","Name":"Evening News","StartDate":"2026-12-21T23:00:00.0000000Z","EndDate":"2026-12-22T00:00:00.0000000Z"},{"Id":"p2","ChannelId":"ch2","Name":"Late Show","StartDate":"2026-12-21T23:00:00.0000000Z","EndDate":"2026-12-22T00:00:00.0000000Z"}],"TotalRecordCount":2}"#
    static let masterPlaylist = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1280x720\nmain.m3u8?x=1\n"
    static let variantPlaylist = "#EXTM3U\n#EXT-X-TARGETDURATION:3\n"
    static func playbackInfo(transcodingURL: String?, liveStreamId: String? = "live-1") -> String {
        var source = #"{"Id":"ms-1","SupportsTranscoding":true"#
        if let transcodingURL { source += #","TranscodingUrl":"\#(transcodingURL)""# }
        if let liveStreamId { source += #","LiveStreamId":"\#(liveStreamId)""# }
        source += "}"
        return #"{"MediaSources":[\#(source)],"PlaySessionId":"play-1"}"#
    }
    static func vodInfo(container: String) -> String {
        #"{"MediaSources":[{"Id":"vod-src","Container":"\#(container)","SupportsDirectStream":true,"MediaStreams":[{"Type":"Video","Codec":"h264","Index":0},{"Type":"Audio","Codec":"aac","Index":1}]}],"PlaySessionId":"vod-play"}"#
    }
}

final class JellyfinAdapterTests: XCTestCase {
    private let baseURL = URL(string: "http://jf.local:8096")!
    private lazy var connection = ServerConnection(
        baseURL: baseURL, kind: .jellyfin, clientName: "RightBack TV", deviceName: "Test Apple TV",
        deviceId: "dev-123", appVersion: "1.0.0"
    )
    private let session = AuthSession(accessToken: "jf-token-1", userId: "user-jf", username: "paul")

    private func makeAdapter(
        session: AuthSession? = nil,
        baseURL: URL? = nil,
        _ handler: @escaping @Sendable (URLRequest) -> HTTPResponseData
    ) -> (JellyfinAdapter, JFTransport) {
        let transport = JFTransport(handler)
        var conn = connection
        if let baseURL {
            conn = ServerConnection(baseURL: baseURL, kind: .jellyfin, deviceId: "dev-123")
        }
        return (JellyfinAdapter(connection: conn, session: session, transport: transport), transport)
    }

    // MARK: Identity & URL layout

    func testAdapterIsPinnedToJellyfinEvenWhenGivenAnEmbyConnection() {
        let embyConnection = ServerConnection(baseURL: baseURL, kind: .emby, deviceId: "d")
        let adapter = JellyfinAdapter(connection: embyConnection, transport: JFTransport { _ in json("{}") })
        XCTAssertEqual(adapter.kind, .jellyfin)
        XCTAssertEqual(adapter.connection.kind, .jellyfin)
        XCTAssertEqual(adapter.connection.deviceId, "d")
        XCTAssertNil(adapter.session)
    }

    func testPublicSystemInfoUsesRootPathAndDecodesProductName() async throws {
        let (adapter, transport) = makeAdapter { _ in json(JF.publicInfo) }
        let info = try await adapter.fetchPublicSystemInfo()
        XCTAssertEqual(info.serverName, "Den Jellyfin")
        XCTAssertEqual(info.productName, "Jellyfin Server")
        XCTAssertEqual(info.version, "10.10.3")
        let request = await transport.last()
        XCTAssertEqual(request?.url?.path, "/System/Info/Public")
        XCTAssertEqual(request?.httpMethod, "GET")
    }

    func testRequestsCarryMediaBrowserAuthorizationHeaderAndNoEmbyPrefix() async throws {
        let (adapter, transport) = makeAdapter(session: session) { _ in json(JF.items) }
        _ = try await adapter.fetchContinueWatching(limit: 5)
        let request = await transport.last()
        XCTAssertEqual(request?.url?.path, "/Users/user-jf/Items/Resume")
        XCTAssertNil(request?.value(forHTTPHeaderField: "X-Emby-Authorization"))
        let header = request?.value(forHTTPHeaderField: "Authorization") ?? ""
        XCTAssertTrue(header.hasPrefix("MediaBrowser "), header)
        XCTAssertTrue(header.contains(#"Client="RightBack TV""#), header)
        XCTAssertTrue(header.contains(#"Device="Test Apple TV""#), header)
        XCTAssertTrue(header.contains(#"DeviceId="dev-123""#), header)
        XCTAssertTrue(header.contains(#"Version="1.0.0""#), header)
        XCTAssertTrue(header.contains(#"Token="jf-token-1""#), header)
        XCTAssertEqual(request?.value(forHTTPHeaderField: "X-Emby-Token"), "jf-token-1")
        XCTAssertTrue(request?.url?.query?.contains("Limit=5") == true)
    }

    func testAnonymousRequestOmitsTokenFromAuthorizationHeader() async throws {
        let (adapter, transport) = makeAdapter { _ in json(JF.publicInfo) }
        _ = try await adapter.fetchPublicSystemInfo()
        let header = await transport.last()?.value(forHTTPHeaderField: "Authorization") ?? ""
        XCTAssertTrue(header.hasPrefix("MediaBrowser "))
        XCTAssertFalse(header.contains("Token="))
    }

    func testReverseProxySubPathIsPreserved() async throws {
        let proxied = URL(string: "https://media.example.org/jellyfin")!
        let (adapter, transport) = makeAdapter(baseURL: proxied) { _ in json(JF.publicInfo) }
        _ = try await adapter.fetchPublicSystemInfo()
        let path = await transport.last()?.url?.path
        XCTAssertEqual(path, "/jellyfin/System/Info/Public")
    }

    func testEmbyClientKeepsEmbyPrefixAndHeader() async throws {
        let transport = JFTransport { _ in json(JF.items) }
        let emby = EmbyClient(
            connection: ServerConnection(baseURL: baseURL, kind: .emby, deviceId: "dev-123"),
            session: session, transport: transport
        )
        _ = try await emby.fetchContinueWatching(limit: 3)
        let request = await transport.last()
        XCTAssertEqual(request?.url?.path, "/emby/Users/user-jf/Items/Resume")
        XCTAssertNotNil(request?.value(forHTTPHeaderField: "X-Emby-Authorization"))
        XCTAssertNil(request?.value(forHTTPHeaderField: "Authorization"))
    }

    // MARK: Auth

    func testAuthenticateByNamePostsCredentialsAndReturnsSession() async throws {
        let (adapter, transport) = makeAdapter { _ in json(JF.auth) }
        let result = try await adapter.authenticate(username: "paul", password: "pw")
        XCTAssertEqual(result.asSession.accessToken, "jf-token-1")
        XCTAssertEqual(result.asSession.userId, "user-jf")
        XCTAssertEqual(result.asSession.serverId, "srv-jf")
        let request = await transport.last()
        XCTAssertEqual(request?.httpMethod, "POST")
        XCTAssertEqual(request?.url?.path, "/Users/AuthenticateByName")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try JSONSerialization.jsonObject(with: request?.httpBody ?? Data()) as? [String: String]
        XCTAssertEqual(body?["Username"], "paul")
        XCTAssertEqual(body?["Pw"], "pw")
    }

    func testBadPasswordSurfacesHTTPStatus() async {
        let (adapter, _) = makeAdapter { _ in json("Invalid user or password", status: 401) }
        do {
            _ = try await adapter.authenticate(username: "paul", password: "nope")
            XCTFail("expected failure")
        } catch let error as EmbyClientError {
            XCTAssertEqual(error, .httpStatus(401, "Invalid user or password"))
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testAuthenticatedEndpointsRequireSession() async {
        let (adapter, transport) = makeAdapter { _ in json(JF.items) }
        do {
            _ = try await adapter.fetchUserViews()
            XCTFail("expected unauthenticated")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .unauthenticated)
        }
        let count = await transport.requests.count
        XCTAssertEqual(count, 0)
    }

    func testWithSessionReturnsAuthenticatedAdapter() async throws {
        let (anon, transport) = makeAdapter { _ in json(JF.items) }
        let authed = anon.withSession(session)
        XCTAssertEqual(authed.session, session)
        XCTAssertEqual(authed.kind, .jellyfin)
        _ = try await authed.fetchUserViews()
        let path = await transport.last()?.url?.path
        XCTAssertEqual(path, "/Users/user-jf/Views")
    }

    // MARK: Library & Live TV routes

    func testLibraryRoutes() async throws {
        let (adapter, transport) = makeAdapter(session: session) { request in
            request.url?.path == "/Users/user-jf/Items/m1" ? json(#"{"Id":"m1","Name":"Movie One","Type":"Movie"}"#) : json(JF.items)
        }
        _ = try await adapter.fetchUserViews()
        let items = try await adapter.fetchLibraryItems(parentId: "lib-9", limit: 12)
        XCTAssertEqual(items.first?.id, "m1")
        _ = try await adapter.fetchContinueWatching(limit: 4)
        _ = try await adapter.client.fetchNextUp(userId: "user-jf", limit: 6)
        _ = try await adapter.client.fetchItemDetail(itemId: "m1", userId: "user-jf")
        let paths = await transport.paths()
        XCTAssertEqual(paths, [
            "/Users/user-jf/Views", "/Users/user-jf/Items", "/Users/user-jf/Items/Resume",
            "/Shows/NextUp", "/Users/user-jf/Items/m1"
        ])
        let query = await transport.requests[1].url?.query ?? ""
        XCTAssertTrue(query.contains("ParentId=lib-9"))
        XCTAssertTrue(query.contains("Limit=12"))
    }

    func testLiveTVChannelsAndPrograms() async throws {
        let (adapter, transport) = makeAdapter(session: session) { request in
            request.url?.path == "/LiveTv/Channels" ? json(JF.channels) : json(JF.programs)
        }
        let channels = try await adapter.fetchLiveTVChannels(limit: 50)
        XCTAssertEqual(channels.map(\.id), ["ch1"])
        XCTAssertEqual(channels.first?.number, "4")
        let programs = try await adapter.fetchLiveTVPrograms(channelIds: ["ch1", "ch2"], limit: 10)
        XCTAssertEqual(programs.count, 2)
        let paths = await transport.paths()
        XCTAssertEqual(paths, ["/LiveTv/Channels", "/LiveTv/Programs"])
        let query = await transport.requests[1].url?.query ?? ""
        XCTAssertTrue(query.contains("ChannelIds=ch1,ch2") || query.contains("ChannelIds=ch1%2Cch2"), query)
    }

    func testMultiHourProgramsAreBatchedAndGroupedByChannel() async throws {
        let (adapter, transport) = makeAdapter(session: session) { _ in json(JF.programs) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let grouped = try await adapter.fetchPrograms(
            channelIds: ["ch1", "ch2"], startDate: start, endDate: start.addingTimeInterval(4 * 3600), userId: nil
        )
        XCTAssertEqual(grouped["ch1"]?.map(\.name), ["Evening News"])
        XCTAssertEqual(grouped["ch2"]?.map(\.name), ["Late Show"])
        let request = await transport.last()
        XCTAssertEqual(request?.url?.path, "/LiveTv/Programs")
        let query = request?.url?.query ?? ""
        XCTAssertTrue(query.contains("MinEndDate="))
        XCTAssertTrue(query.contains("MaxStartDate="))
        XCTAssertTrue(query.contains("UserId=user-jf"))
    }

    // MARK: URL builders

    func testHLSAndImageURLsUseRootPaths() {
        let (adapter, _) = makeAdapter(session: session) { _ in json("{}") }
        let hls = adapter.hlsStreamURL(for: "ch1", mediaSourceId: "ms-1")
        XCTAssertEqual(hls?.path, "/Videos/ch1/master.m3u8")
        let query = hls?.query ?? ""
        XCTAssertTrue(query.contains("MediaSourceId=ms-1"))
        XCTAssertTrue(query.contains("api_key=jf-token-1"))
        XCTAssertTrue(query.contains("DeviceId=dev-123"))
        XCTAssertTrue(query.contains("SegmentContainer=ts"))
        XCTAssertFalse(query.contains("MaxHeight"))

        let image = adapter.primaryImageURL(for: "m1", tag: "abc", maxWidth: 300)
        XCTAssertEqual(image?.path, "/Items/m1/Images/Primary")
        XCTAssertTrue(image?.query?.contains("tag=abc") == true)
        XCTAssertTrue(image?.query?.contains("maxWidth=300") == true)
        XCTAssertFalse(image?.query?.contains("api_key") == true, "artwork URLs must stay credential-free")

        let art = adapter.client.imageURL(itemId: "m1", type: .backdrop, tag: nil, maxWidth: 800)
        XCTAssertEqual(art?.path, "/Items/m1/Images/Backdrop")
    }

    func testConstrainedHLSStreamURLCarriesProfileLimits() {
        let (adapter, _) = makeAdapter(session: session) { _ in json("{}") }
        let url = adapter.client.hlsStreamURL(for: "ch1", mediaSourceId: nil, profile: .multiView)
        let query = url?.query ?? ""
        XCTAssertTrue(query.contains("MaxHeight=720"), query)
        XCTAssertTrue(query.contains("MaxWidth=1280"), query)
        XCTAssertTrue(query.contains("VideoBitrate=4000000"), query)
        XCTAssertTrue(query.contains("VideoCodec=h264"), query)
        XCTAssertFalse(query.contains("hevc"), query)
    }

    // MARK: Capabilities

    func testCapabilitiesNeverProbeWBRBAndCarryServerIdentity() async {
        let (adapter, transport) = makeAdapter(session: session) { _ in json(JF.publicInfo) }
        let caps = await adapter.fetchCapabilities()
        XCTAssertEqual(caps.kind, .jellyfin)
        XCTAssertEqual(caps.serverName, "Den Jellyfin")
        XCTAssertEqual(caps.version, "10.10.3")
        XCTAssertNil(caps.rightBack)
        XCTAssertFalse(caps.hasRightBackPlugin)
        XCTAssertEqual(caps.displayName, "Jellyfin 10.10.3")
        let paths = await transport.paths()
        XCTAssertEqual(paths, ["/System/Info/Public"], "Jellyfin must never request the WBRB plugin endpoint")
    }

    func testCapabilitiesSurvive404AndNetworkFailure() async {
        let (notFound, _) = makeAdapter { _ in HTTPResponseData(data: Data(), statusCode: 404) }
        let a = await notFound.fetchCapabilities()
        XCTAssertEqual(a.kind, .jellyfin)
        XCTAssertNil(a.rightBack)
        XCTAssertNil(a.serverName)
        XCTAssertEqual(a.displayName, "Jellyfin")

        struct Down: HTTPTransport {
            func send(_ request: URLRequest) async throws -> HTTPResponseData { throw EmbyClientError.networkError("offline") }
        }
        let offline = JellyfinAdapter(connection: connection, transport: Down())
        let b = await offline.fetchCapabilities()
        XCTAssertEqual(b.kind, .jellyfin)
        XCTAssertNil(b.rightBack)

        let garbled = JellyfinAdapter(connection: connection, transport: JFTransport { _ in json("<html>nope</html>") })
        let c = await garbled.fetchCapabilities()
        XCTAssertNil(c.rightBack)
    }

    func testEmbyCapabilitiesDegradeOn404AndReportWBRBWhenPresent() async {
        let embyConnection = ServerConnection(baseURL: baseURL, kind: .emby, deviceId: "d")
        let vanilla = EmbyClient(connection: embyConnection, session: session, transport: JFTransport { request in
            request.url?.path.contains("/RightBack/") == true ? HTTPResponseData(data: Data(), statusCode: 404) : json(#"{"Id":"e","ServerName":"Emby","Version":"4.10.0.1"}"#)
        })
        let a = await vanilla.fetchCapabilities()
        XCTAssertEqual(a.kind, .emby)
        XCTAssertNil(a.rightBack)
        XCTAssertEqual(a.displayName, "Emby 4.10.0.1")

        let plugin = EmbyClient(connection: embyConnection, session: session, transport: JFTransport { request in
            if request.url?.path == "/emby/RightBack/Capabilities" {
                return json(#"{"PluginName":"We'll Be Right Back","PluginVersion":"1.2.0","ApiVersion":3}"#)
            }
            return json(#"{"Id":"e","ServerName":"Emby","Version":"4.10.0.1"}"#)
        })
        let b = await plugin.fetchCapabilities()
        XCTAssertEqual(b.rightBack?.pluginVersion, "1.2.0")
        XCTAssertTrue(b.hasRightBackPlugin)
    }

    // MARK: VOD & reporting

    func testResolveVODStreamUsesRootPathsOnJellyfin() async throws {
        let (adapter, transport) = makeAdapter(session: session) { _ in json(JF.vodInfo(container: "mp4")) }
        let stream = try await adapter.client.resolveVODStream(itemId: "m1", userId: "user-jf", resumePositionTicks: 600_000_000)
        XCTAssertEqual(stream.playMethod, .directStream)
        XCTAssertEqual(stream.url.path, "/Videos/m1/stream.mp4")
        XCTAssertTrue(stream.url.query?.contains("Static=true") == true)
        XCTAssertTrue(stream.url.query?.contains("api_key=jf-token-1") == true)
        let request = await transport.last()
        XCTAssertEqual(request?.httpMethod, "POST")
        XCTAssertEqual(request?.url?.path, "/Items/m1/PlaybackInfo")

        let (mkv, _) = self.makeAdapter(session: session) { _ in json(JF.vodInfo(container: "mkv")) }
        let hls = try await mkv.client.resolveVODStream(itemId: "m1", userId: "user-jf")
        XCTAssertEqual(hls.playMethod, .transcode)
        XCTAssertEqual(hls.url.path, "/Videos/m1/master.m3u8")
    }

    func testPlaybackReportingRoutes() async throws {
        let (adapter, transport) = makeAdapter(session: session) { _ in json("") }
        let report = PlaybackReport(itemId: "m1", mediaSourceId: "ms", playSessionId: "ps", positionTicks: 10, playMethod: .transcode)
        try await adapter.client.reportPlaybackStart(report)
        try await adapter.client.reportPlaybackProgress(report)
        try await adapter.client.reportPlaybackStopped(report)
        let paths = await transport.paths()
        XCTAssertEqual(paths, ["/Sessions/Playing", "/Sessions/Playing/Progress", "/Sessions/Playing/Stopped"])
    }

    // MARK: Live stream resolution

    private func liveTransport(
        playbackInfo: String,
        playbackStatus: Int = 200
    ) -> JFTransport {
        JFTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/PlaybackInfo") { return json(playbackInfo, status: playbackStatus) }
            if path.lowercased().hasSuffix("/master.m3u8") { return json(JF.masterPlaylist) }
            if path.hasSuffix("/main.m3u8") { return json(JF.variantPlaylist) }
            return HTTPResponseData(data: Data(), statusCode: 404)
        }
    }

    func testLiveChannelPostsDeviceProfileAndUsesJellyfinTranscodingURL() async throws {
        let info = JF.playbackInfo(transcodingURL: "/videos/ch1/master.m3u8?MediaSourceId=ms-1&LiveStreamId=live-1&VideoCodec=h264")
        let transport = liveTransport(playbackInfo: info)
        let adapter = JellyfinAdapter(connection: connection, session: session, transport: transport)
        let resolved = await adapter.resolveLiveChannelStream(channelId: "ch1")

        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertNil(resolved.appliedProfile)
        XCTAssertEqual(resolved.url.host, "jf.local")
        XCTAssertEqual(resolved.url.path.lowercased(), "/videos/ch1/master.m3u8", "no /emby prefix on Jellyfin")
        XCTAssertTrue(resolved.url.query?.contains("LiveStreamId=live-1") == true)
        XCTAssertTrue(resolved.url.query?.contains("api_key=jf-token-1") == true)

        let paths = await transport.paths()
        XCTAssertEqual(paths.first, "/Items/ch1/PlaybackInfo")
        XCTAssertEqual(paths.count, 3, "PlaybackInfo, master playlist, first variant")
        let post = await transport.requests[0]
        XCTAssertEqual(post.httpMethod, "POST")
        XCTAssertTrue(post.url?.query?.contains("UserId=user-jf") == true)
        XCTAssertTrue(post.url?.query?.contains("AutoOpenLiveStream=true") == true)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: post.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["UserId"] as? String, "user-jf")
        XCTAssertEqual(body["AutoOpenLiveStream"] as? Bool, true)
        XCTAssertEqual(body["EnableDirectPlay"] as? Bool, false)
        let device = try XCTUnwrap(body["DeviceProfile"] as? [String: Any])
        let transcoding = try XCTUnwrap((device["TranscodingProfiles"] as? [[String: Any]])?.first)
        XCTAssertEqual(transcoding["Protocol"] as? String, "hls")
        XCTAssertEqual(transcoding["Container"] as? String, "ts")
        XCTAssertEqual(transcoding["VideoCodec"] as? String, "h264,hevc")
        XCTAssertNil(device["MaxStreamingBitrate"])
    }

    func testJellyfinLiveFallsBackToHandBuiltMasterWithLiveStreamId() async {
        let transport = liveTransport(playbackInfo: JF.playbackInfo(transcodingURL: nil))
        let adapter = JellyfinAdapter(connection: connection, session: session, transport: transport)
        let resolved = await adapter.resolveLiveChannelStream(channelId: "ch1")
        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertEqual(resolved.url.path, "/Videos/ch1/master.m3u8")
        let query = resolved.url.query ?? ""
        XCTAssertTrue(query.contains("MediaSourceId=ms-1"))
        XCTAssertTrue(query.contains("LiveStreamId=live-1"))
        XCTAssertTrue(query.contains("PlaySessionId=play-1"))
        XCTAssertTrue(query.contains("api_key=jf-token-1"))
    }

    func testMultiViewCapsJellyfinStreamTo720pAt4Mbps() async throws {
        // Jellyfin answers with a TranscodingUrl that already asks for a much bigger stream.
        let info = JF.playbackInfo(transcodingURL: "/videos/ch1/master.m3u8?MediaSourceId=ms-1&LiveStreamId=live-1&VideoBitrate=20000000&maxHeight=2160&VideoCodec=hevc,h264")
        let transport = liveTransport(playbackInfo: info)
        let adapter = JellyfinAdapter(connection: connection, session: session, transport: transport)
        let resolved = await adapter.resolveMultiViewStream(channelId: "ch1")

        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertEqual(resolved.appliedProfile, .multiView)
        let items = URLComponents(url: resolved.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ name: String) -> [String] { items.filter { $0.name.lowercased() == name.lowercased() }.compactMap(\.value) }
        XCTAssertEqual(values("MaxHeight"), ["720"], "server value replaced, never duplicated")
        XCTAssertEqual(values("MaxWidth"), ["1280"])
        XCTAssertEqual(values("VideoBitrate"), ["4000000"])
        XCTAssertEqual(values("AudioBitrate"), ["128000"])
        XCTAssertEqual(values("VideoCodec"), ["h264"])
        XCTAssertEqual(values("TranscodingMaxAudioChannels"), ["2"])
        XCTAssertEqual(values("LiveStreamId"), ["live-1"])

        let post = await transport.requests[0]
        XCTAssertTrue(post.url?.query?.contains("MaxStreamingBitrate=4128000") == true)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: post.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["MaxStreamingBitrate"] as? Int, 4_128_000)
        let device = try XCTUnwrap(body["DeviceProfile"] as? [String: Any])
        XCTAssertEqual(device["MaxStreamingBitrate"] as? Int, 4_128_000)
        let transcoding = try XCTUnwrap((device["TranscodingProfiles"] as? [[String: Any]])?.first)
        XCTAssertEqual(transcoding["VideoCodec"] as? String, "h264")
        XCTAssertEqual(transcoding["MaxAudioChannels"] as? String, "2")
        let codecProfiles = try XCTUnwrap(device["CodecProfiles"] as? [[String: Any]])
        let conditions = try XCTUnwrap(codecProfiles.first?["Conditions"] as? [[String: Any]])
        let height = conditions.first { $0["Property"] as? String == "Height" }
        XCTAssertEqual(height?["Value"] as? String, "720")
        XCTAssertEqual(height?["Condition"] as? String, "LessThanEqual")
    }

    func testMultiViewCapsEmbyStreamToo() async throws {
        let embyConnection = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!, kind: .emby, deviceId: "d")
        let info = JF.playbackInfo(transcodingURL: "/videos/100/master.m3u8?MediaSourceId=ms-1&VideoBitrate=25000000&MaxHeight=2160", liveStreamId: nil)
        let transport = liveTransport(playbackInfo: info)
        let emby = EmbyClient(connection: embyConnection, session: session, transport: transport)
        let lineup = try XCTUnwrap(emby.hlsStreamURL(for: "100", mediaSourceId: nil))
        let resolved = await emby.resolveLiveStream(lineupStreamURL: lineup, embyChannelId: "100", profile: .multiView)

        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertEqual(resolved.appliedProfile, .multiView)
        XCTAssertEqual(resolved.url.path.lowercased(), "/emby/videos/100/master.m3u8")
        let items = URLComponents(url: resolved.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name.lowercased() == "maxheight" }.compactMap(\.value), ["720"])
        XCTAssertEqual(items.filter { $0.name.lowercased() == "videobitrate" }.compactMap(\.value), ["4000000"])
        let get = await transport.requests[0]
        XCTAssertEqual(get.httpMethod, "GET", "Emby keeps its plain GET PlaybackInfo")
        XCTAssertEqual(get.url?.path, "/emby/Items/100/PlaybackInfo")
        XCTAssertTrue(get.url?.query?.contains("MaxStreamingBitrate=4128000") == true)
    }

    func testEmbyStandardProfileRequestIsUnchanged() async throws {
        let embyConnection = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!, kind: .emby, deviceId: "d")
        let info = JF.playbackInfo(transcodingURL: "/videos/100/master.m3u8?MediaSourceId=ms-1&MaxHeight=2160", liveStreamId: nil)
        let transport = liveTransport(playbackInfo: info)
        let emby = EmbyClient(connection: embyConnection, session: session, transport: transport)
        let lineup = try XCTUnwrap(emby.hlsStreamURL(for: "100", mediaSourceId: nil))
        let resolved = await emby.resolveLiveStream(lineupStreamURL: lineup, embyChannelId: "100")
        XCTAssertNil(resolved.appliedProfile)
        XCTAssertTrue(resolved.url.query?.contains("MaxHeight=2160") == true)
        let get = await transport.requests[0]
        XCTAssertFalse(get.url?.query?.contains("MaxStreamingBitrate") == true)
    }

    func testFailedPlaybackInfoFallsBackWithoutServerCap() async {
        let transport = liveTransport(playbackInfo: "boom", playbackStatus: 500)
        let adapter = JellyfinAdapter(connection: connection, session: session, transport: transport)
        let resolved = await adapter.resolveMultiViewStream(channelId: "ch1")
        XCTAssertEqual(resolved.kind, .transportStreamFallback)
        XCTAssertNil(resolved.appliedProfile, "a raw fallback cannot honor the server-side cap; the AVPlayer cap still applies")
        XCTAssertTrue(resolved.note?.hasPrefix("Jellyfin HLS unavailable") == true, resolved.note ?? "")
    }

    func testThirdPartyStreamsPassThroughUntouched() async {
        let transport = liveTransport(playbackInfo: "{}")
        let adapter = JellyfinAdapter(connection: connection, session: session, transport: transport)
        let fast = URL(string: "https://cdn.example.com/fast.m3u8")!
        let resolved = await adapter.client.resolveLiveStream(lineupStreamURL: fast, embyChannelId: "ch1", profile: .multiView)
        XCTAssertEqual(resolved, LiveStreamResolution(url: fast, kind: .direct))
        let count = await transport.requests.count
        XCTAssertEqual(count, 0)
    }

    // MARK: URLProtocol-backed transport (no network)

    func testAdapterOverURLSessionStubSendsRootPathAndAuthorizationHeader() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in (200, Data(JF.publicInfo.utf8)) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let transport = URLSessionHTTPTransport(session: URLSession(configuration: configuration))
        let adapter = JellyfinAdapter(connection: connection, transport: transport)
        let info = try await adapter.fetchPublicSystemInfo()
        XCTAssertEqual(info.id, "srv-jf")
        let seen = StubURLProtocol.lastRequest()
        XCTAssertEqual(seen?.url?.path, "/System/Info/Public")
        XCTAssertTrue(seen?.value(forHTTPHeaderField: "Authorization")?.hasPrefix("MediaBrowser ") == true)
    }
}

/// `URLProtocol` stub for `URLSessionHTTPTransport`. State is lock-protected so the type is safely `Sendable`.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) -> (Int, Data))?
    nonisolated(unsafe) private static var recorded: URLRequest?

    static func reset() { lock.lock(); handler = nil; recorded = nil; lock.unlock() }
    static func setHandler(_ h: @escaping @Sendable (URLRequest) -> (Int, Data)) { lock.lock(); handler = h; lock.unlock() }
    static func lastRequest() -> URLRequest? { lock.lock(); defer { lock.unlock() }; return recorded }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.recorded = request
        let handler = Self.handler
        Self.lock.unlock()
        let (status, data) = handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
