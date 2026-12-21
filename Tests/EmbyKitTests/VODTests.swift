import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor VODMockTransport: HTTPTransport {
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

final class VODTests: XCTestCase {
    private let connection = ServerConnection(
        baseURL: URL(string: "http://truenas.local:9096")!,
        deviceName: "Test Apple TV",
        deviceId: "test-tv-01"
    )
    private let session = AuthSession(accessToken: "tok-secret-123", userId: "u1", username: "Paul")

    private func client(_ json: String, status: Int = 200) -> (EmbyClient, VODMockTransport) {
        let transport = VODMockTransport { _ in HTTPResponseData(data: Data(json.utf8), statusCode: status) }
        return (EmbyClient(connection: connection, session: session, transport: transport), transport)
    }

    // MARK: Decoding (shapes captured from Emby 4.10.3.0)

    private let movieJSON = """
    {"Name":"Back to the Future","Id":"1345813","Type":"Movie","MediaType":"Video","ProductionYear":1985,
     "OfficialRating":"PG","CommunityRating":8.5,"RunTimeTicks":67180160000,"Overview":"Marty McFly...",
     "Genres":["Adventure","Comedy"],"Taglines":["He's the only kid..."],"IsFolder":false,
     "PrimaryImageAspectRatio":0.6666,"ImageTags":{"Primary":"p1","Thumb":"t1","Logo":"l1"},
     "BackdropImageTags":["b1"],
     "UserData":{"PlaybackPositionTicks":0,"PlayCount":1,"IsFavorite":false,"Played":true},
     "MediaSources":[{"Id":"mediasource_1345813","Container":"mp4","SupportsDirectPlay":true,"SupportsDirectStream":true,
       "SupportsTranscoding":true,"RunTimeTicks":67180160000,"Bitrate":10794283,
       "MediaStreams":[{"Index":0,"Type":"Video","Codec":"h264","Width":1920,"Height":1080},{"Index":1,"Type":"Audio","Codec":"aac"}]}]}
    """

    private let episodeJSON = """
    {"Name":"Noisy Neighbors","Id":"2861","Type":"Episode","RunTimeTicks":13319306000,"IndexNumber":1,"ParentIndexNumber":1,
     "SeriesName":"Muppet Babies","SeriesId":"416","SeasonId":"2813","SeasonName":"Season 1","PrimaryImageAspectRatio":1.096,
     "ParentBackdropItemId":"416","ParentBackdropImageTags":["bd-tag"],"SeriesPrimaryImageTag":"sp-tag",
     "ImageTags":{"Primary":"ep-tag"},
     "UserData":{"PlayedPercentage":17.93426523874442,"PlaybackPositionTicks":2388719666,"PlayCount":0,"IsFavorite":false,"Played":false}}
    """

    func testMovieDetailDecodesEmby4103Fields() throws {
        let item = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(movieJSON.utf8))
        XCTAssertEqual(item.name, "Back to the Future")
        XCTAssertTrue(item.isMovie)
        XCTAssertEqual(item.officialRating, "PG")
        XCTAssertEqual(item.communityRating, 8.5)
        XCTAssertEqual(item.genres, ["Adventure", "Comedy"])
        XCTAssertEqual(item.backdropImageTags, ["b1"])
        XCTAssertEqual(item.mediaSources?.first?.container, "mp4")
        XCTAssertEqual(item.mediaSources?.first?.videoCodec, "h264")
        XCTAssertEqual(item.mediaSources?.first?.audioCodecs, ["aac"])
        XCTAssertEqual(item.runtimeLabel, "1h 52m")
        XCTAssertEqual(item.resumeProgress, 0)
    }

    func testEpisodeDecodesSeriesLinkageAndResume() throws {
        let item = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(episodeJSON.utf8))
        XCTAssertEqual(item.seriesId, "416")
        XCTAssertEqual(item.seasonId, "2813")
        XCTAssertEqual(item.episodeCode, "S1E1")
        XCTAssertEqual(item.resumeProgress, 0.1793, accuracy: 0.001)
        XCTAssertEqual(item.resumePositionSeconds, 238.87, accuracy: 0.01)
    }

    func testLegacyPayloadWithoutNewFieldsStillDecodes() throws {
        let json = #"{"Id":"1","Name":"Old","Type":"Movie"}"#
        let item = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(json.utf8))
        XCTAssertNil(item.genres)
        XCTAssertNil(item.mediaSources)
    }

    // MARK: Requests

    func testFetchLibraryViews() async throws {
        let (client, transport) = client(#"{"Items":[{"Id":"3","Name":"Movies","CollectionType":"movies"},{"Id":"5","Name":"TV shows","CollectionType":"tvshows"}],"TotalRecordCount":2}"#)
        let views = try await client.fetchLibraryViews(userId: "u1")
        XCTAssertEqual(views.map(\.name), ["Movies", "TV shows"])
        let req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Users/u1/Views")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "X-Emby-Token"), "tok-secret-123")
    }

    func testFetchContinueWatchingAndNextUp() async throws {
        let (client, transport) = client("{\"Items\":[\(episodeJSON)],\"TotalRecordCount\":1}")
        let resume = try await client.fetchContinueWatching(userId: "u1", limit: 7)
        XCTAssertEqual(resume.first?.seriesName, "Muppet Babies")
        var req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Users/u1/Items/Resume")
        XCTAssertTrue(req?.url?.query?.contains("Limit=7") == true)
        XCTAssertTrue(req?.url?.query?.contains("MediaTypes=Video") == true)

        let next = try await client.fetchNextUp(userId: "u1", limit: 5)
        XCTAssertEqual(next.count, 1)
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Shows/NextUp")
        XCTAssertTrue(req?.url?.query?.contains("UserId=u1") == true)
        XCTAssertTrue(req?.url?.query?.contains("Limit=5") == true)
    }

    func testNextUpEmptyIsNotAnError() async throws {
        let (client, _) = client(#"{"Items":[],"TotalRecordCount":0}"#)
        let next = try await client.fetchNextUp(userId: "u1")
        XCTAssertTrue(next.isEmpty)
    }

    func testFetchLibraryItemsQuery() async throws {
        let (client, transport) = client("{\"Items\":[\(movieJSON)],\"TotalRecordCount\":83}")
        let items = try await client.fetchLibraryItems(
            userId: "u1", parentId: "3", includeItemTypes: ["Movie"], searchTerm: "back to", limit: 25
        )
        XCTAssertEqual(items.count, 1)
        let query = await transport.last()?.url?.query ?? ""
        let path = await transport.last()?.url?.path
        XCTAssertEqual(path, "/emby/Users/u1/Items")
        XCTAssertTrue(query.contains("IncludeItemTypes=Movie"))
        XCTAssertTrue(query.contains("ParentId=3"))
        XCTAssertTrue(query.contains("SearchTerm=back%20to") || query.contains("SearchTerm=back+to"))
        XCTAssertTrue(query.contains("Limit=25"))
        XCTAssertTrue(query.contains("Recursive=true"))
    }

    func testSeasonsAndEpisodes() async throws {
        let (client, transport) = client(#"{"Items":[{"Id":"931074","Name":"Season 5","Type":"Season","IndexNumber":5,"SeriesId":"931073"}],"TotalRecordCount":1}"#)
        let seasons = try await client.fetchSeasons(seriesId: "931073", userId: "u1")
        XCTAssertEqual(seasons.first?.indexNumber, 5)
        var req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Shows/931073/Seasons")
        XCTAssertTrue(req?.url?.query?.contains("UserId=u1") == true)

        let (client2, transport2) = self.client("{\"Items\":[\(episodeJSON)],\"TotalRecordCount\":1}")
        let eps = try await client2.fetchEpisodes(seriesId: "416", seasonId: "2813", userId: "u1")
        XCTAssertEqual(eps.first?.id, "2861")
        req = await transport2.last()
        XCTAssertEqual(req?.url?.path, "/emby/Shows/416/Episodes")
        XCTAssertTrue(req?.url?.query?.contains("SeasonId=2813") == true)
    }

    func testFetchItemDetail() async throws {
        let (client, transport) = client(movieJSON)
        let item = try await client.fetchItemDetail(itemId: "1345813", userId: "u1")
        XCTAssertEqual(item.mediaSources?.count, 1)
        let path = await transport.last()?.url?.path
        XCTAssertEqual(path, "/emby/Users/u1/Items/1345813")
    }

    func testHTTPErrorSurfaces() async {
        let (client, _) = client("nope", status: 401)
        do {
            _ = try await client.fetchNextUp(userId: "u1")
            XCTFail("expected error")
        } catch let EmbyClientError.httpStatus(code, _) {
            XCTAssertEqual(code, 401)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    // MARK: Artwork

    func testImageURLHasNoCredentials() throws {
        let (client, _) = client("{}")
        let url = try XCTUnwrap(client.imageURL(itemId: "42", type: .backdrop, tag: "abc", maxWidth: 1280))
        XCTAssertEqual(url.path, "/emby/Items/42/Images/Backdrop")
        let query = url.query ?? ""
        XCTAssertTrue(query.contains("tag=abc"))
        XCTAssertTrue(query.contains("maxWidth=1280"))
        XCTAssertFalse(url.absoluteString.contains("tok-secret-123"))
        XCTAssertFalse(query.lowercased().contains("api_key"))
    }

    func testArtworkSelection() throws {
        let (client, _) = client("{}")
        let movie = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(movieJSON.utf8))
        XCTAssertEqual(client.artworkURL(for: movie, style: .poster)?.path, "/emby/Items/1345813/Images/Primary")
        XCTAssertEqual(client.artworkURL(for: movie, style: .landscape)?.path, "/emby/Items/1345813/Images/Thumb")
        XCTAssertEqual(client.artworkURL(for: movie, style: .backdrop)?.path, "/emby/Items/1345813/Images/Backdrop")

        // Square episode still -> falls back to the show's backdrop for landscape cards.
        let episode = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(episodeJSON.utf8))
        let landscape = try XCTUnwrap(client.artworkURL(for: episode, style: .landscape))
        XCTAssertEqual(landscape.path, "/emby/Items/416/Images/Backdrop")
        XCTAssertTrue(landscape.query?.contains("tag=bd-tag") == true)
        XCTAssertEqual(client.artworkURL(for: episode, style: .poster)?.path, "/emby/Items/2861/Images/Primary")

        let bare = BaseItemDto(id: "9", name: "x", type: "Movie")
        XCTAssertNil(client.artworkURL(for: bare, style: .landscape))
    }

    // MARK: Playback resolution

    private func playbackInfoJSON(container: String, video: String, audio: String) -> String {
        """
        {"PlaySessionId":"ps-1","MediaSources":[{"Id":"mediasource_7","Container":"\(container)","SupportsDirectStream":true,
         "MediaStreams":[{"Type":"Video","Codec":"\(video)"},{"Type":"Audio","Codec":"\(audio)"}]}]}
        """
    }

    func testResolveVODStreamDirectMP4() async throws {
        let (client, transport) = client(playbackInfoJSON(container: "mp4", video: "h264", audio: "aac"))
        let stream = try await client.resolveVODStream(itemId: "7", userId: "u1", resumePositionTicks: 300_000_000)
        XCTAssertEqual(stream.playMethod, .directStream)
        XCTAssertEqual(stream.url.path, "/emby/Videos/7/stream.mp4")
        let query = stream.url.query ?? ""
        XCTAssertTrue(query.contains("Static=true"))
        XCTAssertTrue(query.contains("MediaSourceId=mediasource_7"))
        XCTAssertTrue(query.contains("PlaySessionId=ps-1"))
        XCTAssertTrue(query.contains("api_key=tok-secret-123"))
        XCTAssertEqual(stream.resumePositionSeconds, 30)

        let req = await transport.last()
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/emby/Items/7/PlaybackInfo")
        XCTAssertTrue(req?.url?.query?.contains("UserId=u1") == true)
        XCTAssertTrue(req?.url?.query?.contains("StartTimeTicks=300000000") == true)
    }

    func testResolveVODStreamFallsBackToHLSForMKVAndDTS() async throws {
        let (mkv, _) = client(playbackInfoJSON(container: "mkv", video: "h264", audio: "aac"))
        let a = try await mkv.resolveVODStream(itemId: "7", userId: "u1")
        XCTAssertEqual(a.playMethod, .transcode)
        XCTAssertEqual(a.url.path, "/emby/Videos/7/master.m3u8")
        XCTAssertTrue(a.url.query?.contains("api_key=tok-secret-123") == true)
        XCTAssertTrue(a.url.query?.contains("SegmentContainer=ts") == true)

        let (dts, _) = client(playbackInfoJSON(container: "mp4", video: "h264", audio: "dts"))
        let b = try await dts.resolveVODStream(itemId: "7", userId: "u1")
        XCTAssertEqual(b.playMethod, .transcode)

        let (mpeg2, _) = client(playbackInfoJSON(container: "mp4", video: "mpeg2video", audio: "ac3"))
        let c = try await mpeg2.resolveVODStream(itemId: "7", userId: "u1")
        XCTAssertEqual(c.playMethod, .transcode)
    }

    func testResolveVODStreamRequiresSessionAndSources() async {
        let anon = EmbyClient(connection: connection)
        do {
            _ = try await anon.resolveVODStream(itemId: "7", userId: "u1")
            XCTFail("expected unauthenticated")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .unauthenticated)
        }
        let (empty, _) = client(#"{"MediaSources":[],"PlaySessionId":"x"}"#)
        do {
            _ = try await empty.resolveVODStream(itemId: "7", userId: "u1")
            XCTFail("expected invalidResponse")
        } catch {
            XCTAssertEqual(error as? EmbyClientError, .invalidResponse)
        }
    }

    // MARK: Playback reporting (mock transport only; never the live server)

    func testPlaybackReportingEndpointsAndBodies() async throws {
        let (client, transport) = client("", status: 204)
        let stream = VODStream(
            itemId: "7", url: URL(string: "http://truenas.local:9096/x")!, mediaSourceId: "mediasource_7",
            playSessionId: "ps-1", playMethod: .directStream
        )
        try await client.reportPlaybackStart(PlaybackReport(stream: stream, positionSeconds: 0))
        var req = await transport.last()
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/Playing")

        try await client.reportPlaybackProgress(PlaybackReport(stream: stream, positionSeconds: 12.5, isPaused: true))
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/Playing/Progress")
        let body = try XCTUnwrap(req?.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["ItemId"] as? String, "7")
        XCTAssertEqual(json["MediaSourceId"] as? String, "mediasource_7")
        XCTAssertEqual(json["PlaySessionId"] as? String, "ps-1")
        XCTAssertEqual(json["PositionTicks"] as? Int64, 125_000_000)
        XCTAssertEqual(json["IsPaused"] as? Bool, true)
        XCTAssertEqual(json["PlayMethod"] as? String, "DirectStream")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "X-Emby-Token"), "tok-secret-123")

        try await client.reportPlaybackStopped(PlaybackReport(stream: stream, positionSeconds: 99))
        req = await transport.last()
        XCTAssertEqual(req?.url?.path, "/emby/Sessions/Playing/Stopped")
        let count = await transport.requests.count
        XCTAssertEqual(count, 3)
    }

    func testPlaybackReportingSurfacesServerErrorsAndClampsNegativePosition() async throws {
        let (client, _) = client("denied", status: 403)
        do {
            try await client.reportPlaybackStopped(PlaybackReport(itemId: "7", positionTicks: -5))
            XCTFail("expected error")
        } catch let EmbyClientError.httpStatus(code, _) {
            XCTAssertEqual(code, 403)
        }
        XCTAssertEqual(PlaybackReport(itemId: "7", positionTicks: -5).positionTicks, 0)
    }

    // MARK: Top Shelf

    func testTopShelfCarriesContinueWatchingWithoutCredentials() throws {
        let (client, _) = client("{}")
        let episode = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(episodeJSON.utf8))
        let movie = try EmbyJSON.makeDecoder().decode(BaseItemDto.self, from: Data(movieJSON.utf8))
        let cards = client.topShelfMediaItems(from: [episode, movie], limit: 10)
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards[0].itemId, "2861")
        XCTAssertEqual(cards[0].title, "Noisy Neighbors")
        XCTAssertEqual(cards[0].subtitle, "Muppet Babies · S1E1")
        XCTAssertEqual(cards[0].progressPercent, 17.93, accuracy: 0.05)
        XCTAssertEqual(cards[0].deepLink, "rightbacktv://play/2861")
        XCTAssertNotNil(cards[0].artworkURL)
        XCTAssertFalse(cards[0].artworkURL?.contains("tok-secret-123") ?? false)

        let snapshot = TopShelfSnapshot(liveChannels: [], continueWatching: cards)
        XCTAssertFalse(snapshot.isEmpty)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("tok-secret-123"))
    }
}
