# EmbyKit

Open-source MIT Swift 6 networking and data SDK for **Emby 4.10+** media servers, **Live TV**, and the **We'll Be Right Back (WBRB) v1.1+** companion plugin.

Designed with a clean `MediaServerProvider` protocol so future **Jellyfin** adapters can plug in without changing UI code, and zero external dependencies for fast, portable builds across tvOS 18+, iOS 18+, macOS 15+, and Linux.

## Features

- **`MediaServerProvider` Protocol**: Swift 6 `Sendable` abstraction covering authentication, public server info, VOD libraries, Continue Watching, Live TV channels/EPG, stream URLs, and artwork URLs.
- **`EmbyClient`**: Native Emby 4.10 REST API client using `X-Emby-Authorization` and `X-Emby-Token` headers, HLS & direct stream URL builders, and flexible .NET ISO-8601 date decoding (including 7-digit fractional UTC timestamps).
- **Control Foundation (v1.1)**: Per-install `deviceId` helpers, Emby Sessions listing and remote-control REST APIs, a Swift 6 WebSocket client (`/embywebsocket`), and Live TV `PlaybackReport` payloads so companion apps can steer Apple TV sessions.
- **`RightBackClient`**: Auto-detects the [We'll Be Right Back](https://github.com/CraZyP-industries/emby-right-back) plugin (`GET /emby/RightBack/Capabilities`, degrading cleanly to `nil` on vanilla Emby/Jellyfin servers) and consumes its v1.1 client endpoints:
  - `/emby/RightBack/Client/Lineup` (tier-tagged local/WBRB/FAST channels + now/next EPG)
  - `/emby/RightBack/Client/TopShelf` (Apple TV Top Shelf items with `wbrb://channel/<number>` deep links)
  - `/emby/RightBack/Client/Health` (periodic stream health summaries & per-stream status)
  - `/emby/RightBack/LiveTv/Proxy/Catalog` (user-selectable FAST/IPTV proxy catalog)
  - Combined M3U & merged XMLTV URL builders
  - `/emby/RightBack/OnDemand/Sessions` (WBRB v1.13.1 opt-in on-demand live-style broadcast sessions, HLS/MPEG-TS/M3U URL builders)
- **`RightBackDeepLink`**: Shared URL parser and builder for both `wbrb://` and `rightbacktv://` deep links, built for Home Assistant, Apple HomeKit, and Siri Shortcuts.

## Quick Start

```swift
import EmbyKit
import Foundation

let connection = ServerConnection(
    baseURL: URL(string: "http://emby.local:8096")!,
    clientName: "RightBack TV",
    deviceName: "Living Room Apple TV",
    deviceId: "appletv-living-room",
    appVersion: "1.0.0"
)

let emby = EmbyClient(connection: connection)
let auth = try await emby.authenticate(username: "demo", password: "password")

let authedClient = EmbyClient(connection: connection, session: auth.asSession)
let rightBack = RightBackClient(connection: connection, session: auth.asSession)

if let caps = try await rightBack.detectCapabilities() {
    print("WBRB detected: \(caps.pluginName) v\(caps.pluginVersion)")
    let lineup = try await rightBack.fetchLineup(hideOffline: true, maxChannels: 200)
    print("Loaded \(lineup.channels.count) channels")
}
```

## Deep-Link Specification

Both `wbrb://` (plugin-native) and `rightbacktv://` (app-native) schemes are supported:

| Action | Example URL |
| --- | --- |
| Tune channel (WBRB) | `wbrb://channel/4.1` |
| Tune channel (App) | `rightbacktv://tune?channel=4.1` |
| Play VOD item | `rightbacktv://play?itemId=12345` |
| Open EPG guide | `rightbacktv://guide` or `rightbacktv://guide?tier=local` |
| Open Multi-View (v1.1+) | `rightbacktv://multiview?channels=4.1,7.1` |
| Open FAST source | `rightbacktv://source?id=pluto` |

## Roadmap

- **v1.0**: Emby 4.10 + WBRB v1.1 full client coverage + deep links.
- **v1.1**: Control Foundation (device identity, Sessions remote control, WebSocket) plus Jellyfin `MediaServerProvider` adapter.
- **v1.13.1**: WBRB Phase 4 on-demand live-style broadcast session client.

## License

MIT License — Copyright (c) 2026 Paul Doyle / CraZyP Industries LLC. See [LICENSE](LICENSE).

---

Built by [CraZyP Productions](https://crazypproductions.com), a division of [CraZyP Industries LLC](https://crazypindustries.com). EmbyKit powers [RightBack TV](https://crazypproductions.com/rightbacktv) for Apple TV.
