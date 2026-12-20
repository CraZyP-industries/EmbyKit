import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

/// Sanitized fixtures that mirror the exact JSON shapes of Emby 4.10.3.0 `/emby/LiveTv/Programs`,
/// `/emby/LiveTv/Channels`, and `/emby/Items/{id}/PlaybackInfo` (ids and titles are synthetic).
private enum Fixture {
    static let programs = """
    {"Items":[
     {"Name":"Example Show","ServerId":"srv","Id":"9001","ChannelId":"100","RunTimeTicks":27110000000,"Type":"Program","ImageTags":{},"BackdropImageTags":[],"MediaType":"Video","EndDate":"2026-12-20T19:24:41.0000000Z","StartDate":"2026-12-20T18:39:30.0000000Z","EpisodeTitle":"Pilot","IsSeries":true,"Overview":"A synthetic overview.","Genres":["Drama"]},
     {"Name":"Example Movie","ServerId":"srv","Id":"9002","ChannelId":"100","RunTimeTicks":54000000000,"Type":"Program","EndDate":"2026-12-20T21:24:41.0000000Z","StartDate":"2026-12-20T19:24:41.0000000Z","IsMovie":true,"IsPremiere":true,"IsLive":true},
     {"Name":"Other Channel Show","Id":"9003","ChannelId":"200","EndDate":"2026-12-20T20:00:00.0000000Z","StartDate":"2026-12-20T19:00:00.0000000Z","IsSports":true,"IsNews":false},
     {"Name":"Broken","Id":"9004","ChannelId":"200","EndDate":"2026-12-20T19:00:00.0000000Z","StartDate":"2026-12-20T20:00:00.0000000Z"}
    ],"TotalRecordCount":4}
    """

    static let channels = """
    {"Items":[
     {"Name":"WXYZ 2 (CBS)","ServerId":"srv","Id":"100","Number":"2","ChannelNumber":"2","IsFolder":false,"Type":"TvChannel","ImageTags":{},"BackdropImageTags":[],"MediaType":"Video"},
     {"Name":"Euronews","Id":"201","Number":"110","Type":"TvChannel"},
     {"Name":"Visionaries","Id":"202","Number":"110","Type":"TvChannel"},
     {"Name":"Solo Name","Id":"203","Number":"5000","Type":"TvChannel"}
    ],"TotalRecordCount":4}
    """

    static let playbackInfo = """
    {"MediaSources":[{"Protocol":"Http","Id":"ms-abc","Path":"http://emby.local:8096/emby/RightBack/LiveTv/stream/wxyz-2","Type":"Default","IsRemote":false,"SupportsTranscoding":true,"SupportsDirectPlay":false,"RequiresOpening":true,"OpenToken":"tok_100_x","MediaStreams":[]}],"PlaySessionId":"ps-1"}
    """
}

private actor RecordingTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) -> HTTPResponseData
    private let handler: Handler
    private(set) var requests: [URLRequest] = []

    init(handler: @escaping Handler) { self.handler = handler }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return handler(request)
    }
}

private func okResponse(_ body: String) -> HTTPResponseData {
    HTTPResponseData(data: Data(body.utf8), statusCode: 200)
}

final class LiveEPGTests: XCTestCase {
    private let connection = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!)
    private let session = AuthSession(accessToken: "test-token", userId: "user-1", username: "tester")

    private func lineup(_ number: String, _ name: String, tier: ChannelTier = .fast) -> LineupChannel {
        LineupChannel(
            number: number, name: name, group: "Group", tier: tier, sourceId: "src", sourceName: "Src",
            streamUrl: "https://cdn.example.com/\(number).m3u8", health: .online
        )
    }

    // MARK: Decoding

    func testProgramsDecodeEmby4103ShapeWithSevenDigitDates() throws {
        let decoded = try EmbyJSON.makeDecoder().decode(ItemsResponse<LiveTVProgram>.self, from: Data(Fixture.programs.utf8))
        XCTAssertEqual(decoded.items.count, 4)
        let first = decoded.items[0]
        XCTAssertEqual(first.channelId, "100")
        XCTAssertEqual(first.episodeTitle, "Pilot")
        XCTAssertEqual(first.isSeries, true)
        XCTAssertNil(first.isLive)
        XCTAssertEqual(first.genres, ["Drama"])
        XCTAssertEqual(first.runTimeTicks, 27_110_000_000)
        XCTAssertNotNil(first.startDate)
        XCTAssertEqual(decoded.items[1].isPremiere, true)
        XCTAssertEqual(decoded.items[1].isMovie, true)
    }

    func testGroupProgramsDropsInvalidSortsAndDeduplicates() throws {
        let decoded = try EmbyJSON.makeDecoder().decode(ItemsResponse<LiveTVProgram>.self, from: Data(Fixture.programs.utf8))
        let grouped = EmbyClient.groupPrograms(decoded.items.reversed() + decoded.items)
        XCTAssertEqual(Set(grouped.keys), ["100", "200"])
        XCTAssertEqual(grouped["100"]?.map(\.id), ["9001", "9002"])
        XCTAssertEqual(grouped["200"]?.map(\.id), ["9003"], "end <= start entries must be dropped")
    }

    // MARK: Batching

    func testProgramBatchesDeduplicateAndRespectBatchSize() {
        let ids = (0..<95).map(String.init) + ["3", "", "7"]
        let batches = EmbyClient.programBatches(channelIds: ids, batchSize: 40)
        XCTAssertEqual(batches.map(\.count), [40, 40, 15])
        XCTAssertEqual(Set(batches.flatMap { $0 }).count, 95)
    }

    func testFetchProgramsBatches3500ChannelsWithShortQueryStrings() async throws {
        let transport = RecordingTransport { _ in
            HTTPResponseData(data: Data(#"{"Items":[],"TotalRecordCount":0}"#.utf8), statusCode: 200)
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let ids = (1_345_000..<(1_345_000 + 3_500)).map(String.init)
        let start = Date(timeIntervalSince1970: 1_766_260_000)
        let result = try await client.fetchPrograms(
            channelIds: ids, startDate: start, endDate: start.addingTimeInterval(4 * 3600), userId: nil
        )
        XCTAssertTrue(result.isEmpty)
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 88) // 3,500 / 40 rounded up
        for request in requests {
            XCTAssertLessThan(request.url?.absoluteString.count ?? .max, 700)
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertEqual(query.first { $0.name == "UserId" }?.value, "user-1")
            XCTAssertEqual(query.first { $0.name == "MinEndDate" }?.value?.hasSuffix("Z"), true)
            XCTAssertEqual(request.url?.path, "/emby/LiveTv/Programs")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "test-token")
        }
    }

    func testFetchProgramsSurvivesPartialBatchFailureButThrowsWhenAllFail() async throws {
        let flaky = RecordingTransport { request in
            let ids = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "ChannelIds" }?.value ?? ""
            if ids.hasPrefix("1,") {
                return HTTPResponseData(data: Data("boom".utf8), statusCode: 500)
            }
            return HTTPResponseData(data: Data(Fixture.programs.utf8), statusCode: 200)
        }
        let client = EmbyClient(connection: connection, session: session, transport: flaky)
        let ids = (1...80).map(String.init)
        let partial = try await client.fetchPrograms(
            channelIds: ids, startDate: Date(), endDate: Date().addingTimeInterval(3600), userId: "u",
            batchSize: 40, maxConcurrentBatches: 2
        )
        XCTAssertEqual(partial["100"]?.count, 2)

        let down = RecordingTransport { _ in HTTPResponseData(data: Data("no".utf8), statusCode: 500) }
        let failing = EmbyClient(connection: connection, session: session, transport: down)
        do {
            _ = try await failing.fetchPrograms(channelIds: ["1"], startDate: Date(), endDate: Date(), userId: nil)
            XCTFail("Expected an error when every batch fails")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .httpStatus(500, "no"))
        }
    }

    // MARK: Mapping into EPGChannelRow

    func testChannelMapperHandlesDuplicateNumbers() throws {
        let embyChannels = try EmbyJSON.makeDecoder()
            .decode(ItemsResponse<LiveTVChannel>.self, from: Data(Fixture.channels.utf8)).items
        let lineupChannels = [
            lineup("2", "WXYZ 2 (CBS)", tier: .local),
            lineup("110", "Visionaries"),
            lineup("110x", "Euronews"),
            lineup("5001", "Solo Name"),
            lineup("9999", "Nobody")
        ]
        let map = EmbyChannelMapper.map(lineup: lineupChannels, embyChannels: embyChannels)
        XCTAssertEqual(map["2"], "100")
        XCTAssertEqual(map["110"], "202", "exact number+name must beat the ambiguous number")
        XCTAssertEqual(map["110x"], "201", "falls back to a unique name")
        XCTAssertEqual(map["5001"], "203")
        XCTAssertNil(map["9999"])
    }

    func testLiveRowBuildsSlotsFromEmbyProgramsAndFallsBackToLineup() throws {
        let decoded = try EmbyJSON.makeDecoder().decode(ItemsResponse<LiveTVProgram>.self, from: Data(Fixture.programs.utf8))
        let grouped = EmbyClient.groupPrograms(decoded.items)
        let start = EmbyJSON.parseISO8601Date("2026-12-20T19:00:00.0000000Z")!
        let window = EPGTimelineWindow(startDate: start, endDate: start.addingTimeInterval(4 * 3600))

        let channel = lineup("2", "WXYZ 2 (CBS)", tier: .local)
        let row = EPGChannelRow.live(channel: channel, embyPrograms: grouped["100"] ?? [], window: window)
        XCTAssertEqual(row.programs.map(\.title), ["Example Show", "Example Movie"])
        XCTAssertEqual(row.programs[0].subTitle, "Pilot")
        XCTAssertEqual(row.programs[0].description, "A synthetic overview.")
        XCTAssertEqual(row.programs[0].category, "Drama")
        XCTAssertTrue(row.programs[1].isLive)
        XCTAssertTrue(row.programs[1].isNew)
        let now = EmbyJSON.parseISO8601Date("2026-12-20T19:30:00.0000000Z")!
        XCTAssertEqual(row.currentProgram(at: now)?.title, "Example Movie")
        XCTAssertEqual(row.programs[0].channelNumber, "2")

        let empty = EPGChannelRow.live(channel: channel, embyPrograms: [], window: window)
        XCTAssertFalse(empty.programs.isEmpty, "falls back to the lineup-derived row")
    }

    func testPriorityPlannerPutsLocalsAndWbrbFirstThenCapsFast() {
        var channels = [lineup("2", "Local", tier: .local), lineup("101", "Virtual", tier: .wbrb)]
        channels += (0..<3_500).map { lineup(String(1000 + $0), "Fast \($0)") }
        let initial = EPGPriorityPlanner.initialChannels(from: channels, fastLimit: 120)
        XCTAssertEqual(initial.count, 122)
        XCTAssertEqual(initial.prefix(2).map(\.number), ["2", "101"])
        let slice = EPGPriorityPlanner.window(around: 1_800, in: channels, count: 40)
        XCTAssertEqual(slice.count, 40)
        XCTAssertTrue(slice.contains { $0.number == channels[1_800].number })
    }

    // MARK: Live stream resolution

    func testFastChannelsPlayDirectlyWithoutHittingEmby() async {
        let transport = RecordingTransport { _ in HTTPResponseData(data: Data(), statusCode: 500) }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let url = URL(string: "https://jmp2.uk/plu-abc.m3u8")!
        let resolved = await client.resolveLiveStream(lineupStreamURL: url, embyChannelId: "123")
        XCTAssertEqual(resolved, LiveStreamResolution(url: url, kind: .direct))
        let count = await transport.requests.count
        XCTAssertEqual(count, 0)
    }

    func testWbrbChannelUsesValidatedEmbyHLS() async {
        let transport = RecordingTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/PlaybackInfo") { return okResponse(Fixture.playbackInfo) }
            if path.hasSuffix("/master.m3u8") {
                return okResponse("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=0\nlive.m3u8?MediaSourceId=ms-abc\n")
            }
            if path.hasSuffix("/live.m3u8") { return okResponse("#EXTM3U\n#EXT-X-TARGETDURATION:4\n") }
            return HTTPResponseData(data: Data(), statusCode: 404)
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let stream = URL(string: "http://emby.local:8096/emby/RightBack/LiveTv/stream/wxyz-2")!
        let resolved = await client.resolveLiveStream(lineupStreamURL: stream, embyChannelId: "100")
        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertEqual(resolved.url.path, "/emby/Videos/100/master.m3u8")
        let query = URLComponents(url: resolved.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "MediaSourceId" }?.value, "ms-abc")
        XCTAssertEqual(query.first { $0.name == "api_key" }?.value, "test-token")
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 3)
    }

    func testWbrbChannelFallsBackToRawTransportStreamWhenVariantFails() async {
        let transport = RecordingTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/PlaybackInfo") { return okResponse(Fixture.playbackInfo) }
            if path.hasSuffix("/master.m3u8") { return okResponse("#EXTM3U\nlive.m3u8?x=1\n") }
            return HTTPResponseData(data: Data("Unauthorized".utf8), statusCode: 500)
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let stream = URL(string: "http://emby.local:8096/emby/RightBack/LiveTv/stream/wxyz-2")!
        let resolved = await client.resolveLiveStream(lineupStreamURL: stream, embyChannelId: "100")
        XCTAssertEqual(resolved.kind, .transportStreamFallback)
        XCTAssertTrue(resolved.url.absoluteString.contains("api_key=test-token"))
        XCTAssertTrue(resolved.note?.contains("HTTP 500") == true, resolved.note ?? "nil")
    }

    func testRelativeTranscodingUrlIsResolvedAgainstServer() async {
        let info = #"{"MediaSources":[{"Id":"m1","TranscodingUrl":"/videos/100/master.m3u8?MediaSourceId=m1&api_key=abc"}],"PlaySessionId":"p"}"#
        let transport = RecordingTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/PlaybackInfo") { return okResponse(info) }
            return okResponse("#EXTM3U\n")
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let stream = URL(string: "http://emby.local:8096/emby/RightBack/LiveTv/stream/wxyz-2")!
        let resolved = await client.resolveLiveStream(lineupStreamURL: stream, embyChannelId: "100")
        XCTAssertEqual(resolved.kind, .embyHLS)
        XCTAssertEqual(resolved.url.absoluteString, "http://emby.local:8096/emby/videos/100/master.m3u8?MediaSourceId=m1&api_key=abc")
    }

    func testLiveStreamOpeningUsesSixtySecondTimeoutWhileJSONStaysSnappy() async throws {
        let transport = RecordingTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/PlaybackInfo") { return okResponse(Fixture.playbackInfo) }
            if path.hasSuffix("/master.m3u8") { return okResponse("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=0\nlive.m3u8?x=1\n") }
            return okResponse("#EXTM3U\n#EXT-X-TARGETDURATION:4\n")
        }
        let client = EmbyClient(connection: connection, session: session, transport: transport)
        let stream = URL(string: "http://emby.local:8096/emby/RightBack/LiveTv/stream/wcbs-2")!
        let resolved = await client.resolveLiveStream(lineupStreamURL: stream, embyChannelId: "100")
        XCTAssertEqual(resolved.kind, .embyHLS)
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 3)
        for request in requests {
            XCTAssertEqual(request.timeoutInterval, 60, "\(request.url?.path ?? "")")
        }
        XCTAssertEqual(EmbyClient.liveStreamOpenTimeout, 60)
        let json = try client.makeRequest(path: "/emby/LiveTv/Channels")
        XCTAssertEqual(json.timeoutInterval, 30)
        XCTAssertLessThan(json.timeoutInterval, EmbyClient.liveStreamOpenTimeout)
    }
}
