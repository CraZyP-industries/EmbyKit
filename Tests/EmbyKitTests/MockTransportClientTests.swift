import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor MockHTTPTransport: HTTPTransport {
    private var handler: @Sendable (URLRequest) async throws -> HTTPResponseData
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) async throws -> HTTPResponseData) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        recordedRequests.append(request)
        return try await handler(request)
    }

    func lastRequest() -> URLRequest? {
        recordedRequests.last
    }
}

final class MockTransportClientTests: XCTestCase {
    private let connection = ServerConnection(
        baseURL: URL(string: "http://emby.local:8096")!,
        clientName: "RightBack TV",
        deviceName: "Test Apple TV",
        deviceId: "test-tv-01",
        appVersion: "1.0.0"
    )

    private let session = AuthSession(
        accessToken: "mock-session-token",
        userId: "user-42",
        username: "Tester"
    )

    func testEmbyClientSendsAuthHeadersAndQueryParams() async throws {
        let transport = MockHTTPTransport { _ in
            let body = #"{"Items":[],"TotalRecordCount":0}"#.data(using: .utf8)!
            return HTTPResponseData(data: body, statusCode: 200)
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let items = try await client.fetchContinueWatching(limit: 10)
        XCTAssertTrue(items.isEmpty)

        let req = await transport.lastRequest()
        XCTAssertEqual(req?.url?.path, "/emby/Users/user-42/Items/Resume")
        XCTAssertTrue(req?.url?.query?.contains("Limit=10") == true)
        XCTAssertEqual(req?.value(forHTTPHeaderField: "X-Emby-Token"), "mock-session-token")
        XCTAssertTrue(req?.value(forHTTPHeaderField: "X-Emby-Authorization")?.contains("RightBack TV") == true)
    }

    func testRightBackClientDegradesGracefullyOn404() async throws {
        let transport = MockHTTPTransport { _ in
            HTTPResponseData(data: Data(), statusCode: 404)
        }
        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let caps = try await client.detectCapabilities()
        XCTAssertNil(caps)
    }

    func testRightBackClientLineupQueryParams() async throws {
        let transport = MockHTTPTransport { _ in
            let body = """
            {
              "GeneratedUtc": "2026-12-20T18:55:00Z",
              "TotalChannels": 0,
              "VirtualChannels": 0,
              "ProxyChannels": 0,
              "DuplicatesRemoved": 0,
              "OfflineExcluded": 0,
              "TruncatedByMaxChannels": false,
              "Channels": []
            }
            """.data(using: .utf8)!
            return HTTPResponseData(data: body, statusCode: 200)
        }

        let client = RightBackClient(connection: connection, session: session, transport: transport)
        let lineup = try await client.fetchLineup(
            sources: ["pluto-us", "tubi"],
            dedupe: true,
            hideOffline: true,
            maxChannels: 50
        )
        XCTAssertEqual(lineup.totalChannels, 0)

        let req = await transport.lastRequest()
        XCTAssertEqual(req?.url?.path, "/emby/RightBack/Client/Lineup")
        let query = req?.url?.query ?? ""
        XCTAssertTrue(query.contains("sources=pluto-us,tubi"))
        XCTAssertTrue(query.contains("dedupe=true"))
        XCTAssertTrue(query.contains("hideOffline=true"))
        XCTAssertTrue(query.contains("maxChannels=50"))
    }

    func testCombinedPlaylistURLBuilders() {
        let client = RightBackClient(connection: connection, session: session)
        let m3u = client.combinedM3UURL(sources: ["pluto-us"], dedupe: true, hideOffline: true, maxChannels: 100)
        XCTAssertEqual(m3u?.path, "/emby/RightBack/LiveTv/Combined/channels.m3u")
        XCTAssertTrue(m3u?.query?.contains("maxChannels=100") == true)

        let xmltv = client.combinedXMLTVURL(sources: ["pluto-us"], hours: 48)
        XCTAssertEqual(xmltv?.path, "/emby/RightBack/LiveTv/Combined/guide.xmltv")
        XCTAssertTrue(xmltv?.query?.contains("hours=48") == true)
    }
}
