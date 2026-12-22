import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor DetectTransport: HTTPTransport {
    private let routes: [String: String]
    private(set) var paths: [String] = []

    /// `routes`: URL path -> JSON body; any other path answers 404.
    init(routes: [String: String]) { self.routes = routes }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        let path = request.url?.path ?? ""
        paths.append(path)
        guard let body = routes[path] else { return HTTPResponseData(data: Data(), statusCode: 404) }
        return HTTPResponseData(data: Data(body.utf8), statusCode: 200)
    }
}

final class MediaServerDetectorTests: XCTestCase {
    private let url = URL(string: "http://192.168.1.50:8096")!
    private let jellyfinInfo = #"{"ServerName":"Den","Version":"10.10.3","ProductName":"Jellyfin Server","Id":"j1"}"#
    private let embyInfo = #"{"ServerName":"Emby","Version":"4.10.0.1","Id":"e1"}"#

    // MARK: classify

    func testClassifyByProductName() {
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "4.8", productName: "Jellyfin Server")), .jellyfin)
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "10.9", productName: "Emby Server")), .emby)
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "4.8", productName: "JELLYFIN")), .jellyfin)
    }

    func testClassifyFallsBackToVersionThenEmby() {
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "10.9.11")), .jellyfin)
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "4.10.0.1")), .emby)
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "")), .emby)
        XCTAssertEqual(MediaServerDetector.classify(.init(id: "1", serverName: "x", version: "beta")), .emby)
    }

    func testProductNameIsOptionalWhenDecoding() throws {
        let info = try EmbyJSON.makeDecoder().decode(PublicSystemInfo.self, from: Data(embyInfo.utf8))
        XCTAssertNil(info.productName)
        XCTAssertEqual(info.version, "4.10.0.1")
    }

    // MARK: detect

    func testAutoDetectFindsJellyfinOnRootPath() async throws {
        let transport = DetectTransport(routes: ["/System/Info/Public": jellyfinInfo])
        let found = try await MediaServerDetector.detect(baseURL: url, transport: transport)
        XCTAssertEqual(found.kind, .jellyfin)
        XCTAssertEqual(found.info.serverName, "Den")
        XCTAssertEqual(found.baseURL, url)
        let paths = await transport.paths
        XCTAssertEqual(paths, ["/System/Info/Public"])
    }

    func testAutoDetectClassifiesEmbyThatAnswersOnRootPath() async throws {
        let transport = DetectTransport(routes: ["/System/Info/Public": embyInfo, "/emby/System/Info/Public": embyInfo])
        let found = try await MediaServerDetector.detect(baseURL: url, transport: transport)
        XCTAssertEqual(found.kind, .emby)
    }

    func testAutoDetectFallsBackToEmbyPrefixedPath() async throws {
        let transport = DetectTransport(routes: ["/emby/System/Info/Public": embyInfo])
        let found = try await MediaServerDetector.detect(baseURL: url, transport: transport)
        XCTAssertEqual(found.kind, .emby)
        let paths = await transport.paths
        XCTAssertEqual(paths, ["/System/Info/Public", "/emby/System/Info/Public"])
    }

    func testAutoDetectThrowsWhenNothingAnswers() async {
        let transport = DetectTransport(routes: [:])
        do {
            _ = try await MediaServerDetector.detect(baseURL: url, transport: transport)
            XCTFail("expected failure")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .httpStatus(404, ""))
        }
    }

    func testForcedKindTrustsTheUserAndUsesThatLayout() async throws {
        let embyTransport = DetectTransport(routes: ["/emby/System/Info/Public": jellyfinInfo])
        let forcedEmby = try await MediaServerDetector.detect(baseURL: url, forcedKind: .emby, transport: embyTransport)
        XCTAssertEqual(forcedEmby.kind, .emby, "an explicit choice wins over classification")
        let embyPaths = await embyTransport.paths
        XCTAssertEqual(embyPaths, ["/emby/System/Info/Public"])

        let jfTransport = DetectTransport(routes: ["/System/Info/Public": jellyfinInfo])
        let forcedJF = try await MediaServerDetector.detect(baseURL: url, forcedKind: .jellyfin, transport: jfTransport)
        XCTAssertEqual(forcedJF.kind, .jellyfin)
        let jfPaths = await jfTransport.paths
        XCTAssertEqual(jfPaths, ["/System/Info/Public"])
    }

    func testForcedKindStillFailsWhenUnreachable() async {
        let transport = DetectTransport(routes: [:])
        do {
            _ = try await MediaServerDetector.detect(baseURL: url, forcedKind: .jellyfin, transport: transport)
            XCTFail("expected failure")
        } catch {
            XCTAssertTrue(error is EmbyClientError)
        }
        let paths = await transport.paths
        XCTAssertEqual(paths, ["/System/Info/Public"])
    }

    // MARK: factory & profile

    func testFactoryPicksBackendByKind() {
        let jf = MediaServerFactory.makeProvider(connection: ServerConnection(baseURL: url, kind: .jellyfin))
        XCTAssertTrue(jf is JellyfinAdapter)
        XCTAssertEqual(jf.kind, .jellyfin)
        let emby = MediaServerFactory.makeProvider(connection: ServerConnection(baseURL: url, kind: .emby))
        XCTAssertTrue(emby is EmbyClient)
        XCTAssertEqual(emby.kind, .emby)
        XCTAssertEqual(MediaServerFactory.makeClient(connection: ServerConnection(baseURL: url, kind: .jellyfin)).connection.kind, .jellyfin)
    }

    func testPlaybackProfileMultiViewGuardrailValues() {
        let p = PlaybackProfile.multiView
        XCTAssertTrue(p.isConstrained)
        XCTAssertEqual(p.maxHeight, 720)
        XCTAssertEqual(p.maxWidth, 1280)
        XCTAssertEqual(p.maxVideoBitrate, 4_000_000)
        XCTAssertEqual(p.peakBitRate, 4_128_000)
        XCTAssertEqual(p.maximumResolution?.width, 1280)
        XCTAssertEqual(p.maximumResolution?.height, 720)
        XCTAssertEqual(p.videoCodecs, ["h264"])
        XCTAssertFalse(PlaybackProfile.standard.isConstrained)
        XCTAssertNil(PlaybackProfile.standard.peakBitRate)
        XCTAssertNil(PlaybackProfile.standard.maximumResolution)
        XCTAssertTrue(PlaybackProfile.standard.queryItems.isEmpty)
    }

    func testPlaybackProfileApplyIsIdempotentAndCaseInsensitive() throws {
        let original = try XCTUnwrap(URL(string: "http://h:1/Videos/1/master.m3u8?maxheight=1080&VIDEOBITRATE=9000000&MediaSourceId=a&VideoCodec=hevc"))
        let once = PlaybackProfile.multiView.applying(to: original)
        let twice = PlaybackProfile.multiView.applying(to: once)
        XCTAssertEqual(once, twice)
        let items = URLComponents(url: once, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name.lowercased() == "maxheight" }.count, 1)
        XCTAssertEqual(items.filter { $0.name.lowercased() == "videobitrate" }.compactMap(\.value), ["4000000"])
        XCTAssertEqual(items.filter { $0.name.lowercased() == "videocodec" }.compactMap(\.value), ["h264"])
        XCTAssertTrue(items.contains { $0.name == "MediaSourceId" && $0.value == "a" })
        XCTAssertEqual(PlaybackProfile.standard.applying(to: original), original)
    }

    func testPlaybackProfileDerivesWidthFrom16x9WhenOnlyHeightIsSet() {
        let p = PlaybackProfile(name: "h", maxHeight: 480)
        XCTAssertEqual(p.maximumResolution?.width, 853)
        XCTAssertEqual(p.maximumResolution?.height, 480)
    }
}
