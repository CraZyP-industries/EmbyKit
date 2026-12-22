import Foundation
import XCTest
@testable import EmbyKit

final class EmbyDecodingTests: XCTestCase {
    private let decoder = EmbyJSON.makeDecoder()

    func testDecodePublicSystemInfo() throws {
        let json = """
        {
          "Id": "server-abc-123",
          "ServerName": "Home Media Server",
          "Version": "4.10.3.0",
          "LocalAddress": "http://emby.local:8096",
          "WanAddress": "https://emby.example.com"
        }
        """.data(using: .utf8)!

        let info = try decoder.decode(PublicSystemInfo.self, from: json)
        XCTAssertEqual(info.id, "server-abc-123")
        XCTAssertEqual(info.serverName, "Home Media Server")
        XCTAssertEqual(info.version, "4.10.3.0")
    }

    func testDecodeAuthenticationResult() throws {
        let json = """
        {
          "User": {
            "Id": "user-001",
            "Name": "DemoViewer",
            "ServerId": "server-abc-123",
            "HasPassword": true
          },
          "AccessToken": "demo-token-placeholder",
          "ServerId": "server-abc-123"
        }
        """.data(using: .utf8)!

        let auth = try decoder.decode(AuthenticationResult.self, from: json)
        XCTAssertEqual(auth.user.id, "user-001")
        XCTAssertEqual(auth.user.name, "DemoViewer")
        XCTAssertEqual(auth.asSession.accessToken, "demo-token-placeholder")
        XCTAssertEqual(auth.asSession.serverId, "server-abc-123")
    }

    func testDecodeContinueWatchingItems() throws {
        let json = """
        {
          "Items": [
            {
              "Id": "item-9001",
              "Name": "Pilot",
              "Type": "Episode",
              "SeriesName": "Retro Sci-Fi",
              "ParentIndexNumber": 1,
              "IndexNumber": 1,
              "ProductionYear": 1995,
              "RunTimeTicks": 26400000000,
              "ImageTags": { "Primary": "abc123" },
              "UserData": {
                "PlaybackPositionTicks": 13200000000,
                "Played": false,
                "PlayedPercentage": 50.0
              }
            }
          ],
          "TotalRecordCount": 1
        }
        """.data(using: .utf8)!

        let response = try decoder.decode(ItemsResponse<BaseItemDto>.self, from: json)
        XCTAssertEqual(response.totalRecordCount, 1)
        let item = try XCTUnwrap(response.items.first)
        XCTAssertEqual(item.seriesName, "Retro Sci-Fi")
        XCTAssertEqual(item.runtimeSeconds ?? 0, 2640.0, accuracy: 0.1)
        XCTAssertEqual(item.resumeProgress, 0.5, accuracy: 0.001)
    }

    func testDecodeLiveTVChannelAndProgramDates() throws {
        let json = """
        {
          "Items": [
            {
              "Id": "chan-4-1",
              "Name": "WNBC",
              "Number": "4.1",
              "ChannelType": "TV",
              "CurrentProgram": {
                "Id": "prog-101",
                "ChannelId": "chan-4-1",
                "Name": "Evening News",
                "StartDate": "2026-12-20T18:00:00.0000000Z",
                "EndDate": "2026-12-20T19:00:00Z",
                "IsLive": true,
                "IsNews": true
              }
            }
          ],
          "TotalRecordCount": 1
        }
        """.data(using: .utf8)!

        let response = try decoder.decode(ItemsResponse<LiveTVChannel>.self, from: json)
        let channel = try XCTUnwrap(response.items.first)
        XCTAssertEqual(channel.number, "4.1")
        XCTAssertEqual(channel.currentProgram?.name, "Evening News")
        XCTAssertNotNil(channel.currentProgram?.startDate)
        XCTAssertNotNil(channel.currentProgram?.endDate)
    }

    func testDecodeMediaStreamAspectRatioAndInterlaced() throws {
        let json = """
        {
          "Id": "ms-1",
          "Container": "ts",
          "SupportsDirectPlay": true,
          "MediaStreams": [
            {
              "Index": 0,
              "Type": "Video",
              "Codec": "mpeg2video",
              "Width": 720,
              "Height": 480,
              "AspectRatio": "4:3",
              "IsInterlaced": true
            },
            {
              "Index": 1,
              "Type": "Audio",
              "Codec": "ac3",
              "Language": "eng"
            }
          ]
        }
        """.data(using: .utf8)!

        let source = try decoder.decode(MediaSourceDto.self, from: json)
        let video = try XCTUnwrap(source.primaryVideoStream)
        XCTAssertEqual(video.width, 720)
        XCTAssertEqual(video.height, 480)
        XCTAssertEqual(video.aspectRatio, "4:3")
        XCTAssertEqual(video.isInterlaced, true)
        XCTAssertEqual(video.parsedAspectRatio ?? 0, 4.0 / 3.0, accuracy: 0.001)
    }

    func testDecodeMediaStreamMissingAspectRatioAndInterlaced() throws {
        let json = """
        {
          "Index": 0,
          "Type": "Video",
          "Codec": "h264",
          "Width": 1920,
          "Height": 1080
        }
        """.data(using: .utf8)!

        let stream = try decoder.decode(MediaStreamDto.self, from: json)
        XCTAssertNil(stream.aspectRatio)
        XCTAssertNil(stream.isInterlaced)
        XCTAssertEqual(stream.parsedAspectRatio ?? 0, 16.0 / 9.0, accuracy: 0.001)
    }
}
