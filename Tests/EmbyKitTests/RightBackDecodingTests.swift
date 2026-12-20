import Foundation
import XCTest
@testable import EmbyKit

final class RightBackDecodingTests: XCTestCase {
    private let decoder = EmbyJSON.makeDecoder()

    func testDecodeCapabilities() throws {
        let json = """
        {
          "PluginName": "We'll Be Right Back",
          "PluginId": "b7d484d4-4e2a-45b2-af81-be8376a07cee",
          "PluginVersion": "1.1.0.0",
          "ApiVersion": 1,
          "ChapterPrefix": "WBRB Break",
          "Features": {
            "BreakChapters": true,
            "Lineup": true
          },
          "Endpoints": {
            "Capabilities": "/RightBack/Capabilities",
            "Lineup": "/RightBack/Lineup"
          },
          "FillerClipCount": 420
        }
        """.data(using: .utf8)!

        let caps = try decoder.decode(RightBackCapabilities.self, from: json)
        XCTAssertEqual(caps.pluginName, "We'll Be Right Back")
        XCTAssertEqual(caps.pluginVersion, "1.1.0.0")
        XCTAssertEqual(caps.apiVersion, 1)
        XCTAssertEqual(caps.features["Lineup"], true)
        XCTAssertEqual(caps.fillerClipCount, 420)
    }

    func testDecodeProxyCatalog() throws {
        let json = """
        {
          "TotalSources": 2,
          "EnabledCount": 1,
          "Catalog": [
            {
              "Id": "pluto-us",
              "Name": "Pluto TV (US)",
              "Description": "Free ad-supported streaming channels",
              "ReservePreset": "fast-pluto",
              "Offset": 2000,
              "ChannelBand": "2000-2999",
              "ShiftAll": true,
              "SourceUrl": "https://example.com/pluto.m3u",
              "EpgUrl": "https://example.com/pluto.xml",
              "EnabledInCatalog": true,
              "HasCustomOverride": false,
              "EffectivelyEnabled": true,
              "ProxyPath": "/emby/RightBack/LiveTv/Proxy/m3u?source=pluto-us"
            }
          ]
        }
        """.data(using: .utf8)!

        let catalog = try decoder.decode(ProxyCatalogResponse.self, from: json)
        XCTAssertEqual(catalog.totalSources, 2)
        XCTAssertEqual(catalog.enabledCount, 1)
        XCTAssertEqual(catalog.catalog.first?.id, "pluto-us")
        XCTAssertNil(catalog.catalog.first?.caveat)
    }

    func testDecodeClientLineupWithSevenDigitFractionalSeconds() throws {
        let json = """
        {
          "GeneratedUtc": "2026-12-20T18:53:54.5302776Z",
          "TotalChannels": 2,
          "VirtualChannels": 1,
          "ProxyChannels": 1,
          "DuplicatesRemoved": 0,
          "OfflineExcluded": 0,
          "TruncatedByMaxChannels": false,
          "Channels": [
            {
              "Number": "2",
              "Name": "Local Channel 2",
              "Group": "Locals",
              "Tier": "local",
              "SourceId": "wbrb-virtual",
              "SourceName": "We'll Be Right Back",
              "StreamUrl": "http://emby.local:8096/emby/RightBack/LiveTv/stream/2",
              "TvgId": "local.2",
              "Health": "Online",
              "IsLocal": true,
              "IsWbrbVirtual": true,
              "CurrentProgram": {
                "Title": "Saturday Morning Cartoons",
                "SubTitle": "Episode 4",
                "Description": "Classic animated shorts with retro bumpers.",
                "StartUtc": "2026-12-20T18:30:00.0000000Z",
                "EndUtc": "2026-12-20T19:00:00.0000000Z",
                "ProgressPercent": 78.5
              },
              "NextProgram": {
                "Title": "Afternoon Movie",
                "StartUtc": "2026-12-20T19:00:00Z",
                "EndUtc": "2026-12-20T21:00:00Z",
                "ProgressPercent": 0.0
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let lineup = try decoder.decode(ClientLineupResponse.self, from: json)
        XCTAssertEqual(lineup.totalChannels, 2)
        let ch = try XCTUnwrap(lineup.channels.first)
        XCTAssertEqual(ch.tier, .local)
        XCTAssertEqual(ch.health, .online)
        XCTAssertTrue(ch.isLocal)
        XCTAssertEqual(ch.currentProgram?.title, "Saturday Morning Cartoons")
        XCTAssertEqual(ch.nextProgram?.title, "Afternoon Movie")
    }

    func testDecodeTopShelf() throws {
        let json = """
        {
          "GeneratedUtc": "2026-12-20T18:53:36.2896334Z",
          "Items": [
            {
              "ChannelNumber": "4.1",
              "ChannelName": "Local 4",
              "SourceId": "wbrb",
              "IsLocal": true,
              "IsWbrbVirtual": false,
              "StreamUrl": "http://emby.local:8096/stream/4.1",
              "ProgramTitle": "Evening Broadcast",
              "StartUtc": "2026-12-20T18:00:00Z",
              "EndUtc": "2026-12-20T19:00:00Z",
              "ProgressPercent": 42.0,
              "DeepLink": "wbrb://channel/4.1"
            }
          ]
        }
        """.data(using: .utf8)!

        let topShelf = try decoder.decode(TopShelfResponse.self, from: json)
        XCTAssertEqual(topShelf.items.count, 1)
        XCTAssertEqual(topShelf.items[0].deepLink, "wbrb://channel/4.1")
        XCTAssertNil(topShelf.items[0].artworkUrl)
    }

    func testDecodeClientHealthWithOmittedStreams() throws {
        let json = """
        {
          "GeneratedUtc": "2026-12-20T18:53:42.7693020Z",
          "PeriodicCheckEnabled": true,
          "AutoHideOfflineStreams": false,
          "FailureThreshold": 2,
          "Sources": [
            {
              "SourceId": "pluto-us",
              "Total": 120,
              "Online": 118,
              "Offline": 2,
              "Unknown": 0,
              "LastCheckedUtc": "2026-12-20T18:50:00Z"
            }
          ]
        }
        """.data(using: .utf8)!

        let health = try decoder.decode(ClientHealthResponse.self, from: json)
        XCTAssertTrue(health.periodicCheckEnabled)
        XCTAssertEqual(health.failureThreshold, 2)
        XCTAssertEqual(health.sources.count, 1)
        XCTAssertTrue(health.streams.isEmpty)
    }
}
