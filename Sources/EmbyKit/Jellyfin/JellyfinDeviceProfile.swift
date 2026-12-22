import Foundation

/// Builds the Jellyfin `PlaybackInfo` request body for Apple TV (HLS over MPEG-TS, H.264/HEVC, AAC/AC-3/E-AC-3).
///
/// Jellyfin only returns a `TranscodingUrl` when the client sends a `DeviceProfile`, so live channels and
/// Multi-View quadrants always send one. A constrained `PlaybackProfile` (Multi-View) narrows it to H.264, a maximum
/// height / width and `MaxStreamingBitrate`.
enum JellyfinDeviceProfile {
    static func playbackInfoBody(
        userId: String?,
        profile: PlaybackProfile,
        autoOpenLiveStream: Bool,
        enableDirectPlay: Bool
    ) -> [String: Any] {
        let videoCodecs = (profile.videoCodecs ?? ["h264", "hevc"]).joined(separator: ",")
        var transcoding: [String: Any] = [
            "Container": "ts",
            "Type": "Video",
            "Protocol": "hls",
            "Context": "Streaming",
            "VideoCodec": videoCodecs,
            "AudioCodec": "aac,ac3,eac3",
            "MaxAudioChannels": String(profile.maxAudioChannels ?? 6),
            "MinSegments": 1,
            "BreakOnNonKeyFrames": true
        ]
        if profile.maxVideoBitrate != nil { transcoding["EstimateContentLength"] = false }

        var codecProfiles: [[String: Any]] = []
        func condition(_ property: String, _ value: Int) -> [String: Any] {
            ["Condition": "LessThanEqual", "Property": property, "Value": String(value), "IsRequired": false]
        }
        var videoConditions: [[String: Any]] = []
        if let maxHeight = profile.maxHeight { videoConditions.append(condition("Height", maxHeight)) }
        if let maxWidth = profile.maxWidth { videoConditions.append(condition("Width", maxWidth)) }
        if let bitrate = profile.maxVideoBitrate { videoConditions.append(condition("VideoBitrate", bitrate)) }
        if !videoConditions.isEmpty {
            codecProfiles.append(["Type": "Video", "Conditions": videoConditions])
        }

        var deviceProfile: [String: Any] = [
            "Name": "RightBack TV (Apple TV)",
            "DirectPlayProfiles": [
                [
                    "Container": "mp4,m4v,mov",
                    "Type": "Video",
                    "VideoCodec": profile.videoCodecs?.joined(separator: ",") ?? "h264,hevc",
                    "AudioCodec": "aac,ac3,eac3,mp3,alac"
                ]
            ],
            "TranscodingProfiles": [transcoding],
            "CodecProfiles": codecProfiles,
            "SubtitleProfiles": [["Format": "vtt", "Method": "External"]]
        ]
        if let peak = profile.peakBitRate { deviceProfile["MaxStreamingBitrate"] = peak }

        var body: [String: Any] = [
            "DeviceProfile": deviceProfile,
            "AutoOpenLiveStream": autoOpenLiveStream,
            "EnableDirectPlay": enableDirectPlay,
            "EnableDirectStream": enableDirectPlay,
            "EnableTranscoding": true
        ]
        if let userId, !userId.isEmpty { body["UserId"] = userId }
        if let peak = profile.peakBitRate { body["MaxStreamingBitrate"] = peak }
        return body
    }
}
