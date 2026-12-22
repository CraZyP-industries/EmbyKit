import Foundation

/// Phosphor mask geometry used by Woodgrain CRT presets.
public enum WoodgrainMaskStyle: String, Codable, CaseIterable, Sendable, Equatable, Hashable {
    case none
    case apertureGrille
    case slotMask
    case shadowMask
}

/// Validated, data-only custom preset parameters for the Woodgrain CRT engine.
/// Every numeric parameter is clamped to safe bounds on decode/normalization so untrusted JSON
/// imports can never cause NaN, division by zero, or GPU hang/overdrive.
public struct WoodgrainCustomPreset: Codable, Sendable, Equatable, Hashable {
    public static let supportedSchema = "rightbacktv.crt/1"

    public let schema: String
    public let name: String
    public let scanlineIntensity: Double
    public let scanlineSharpness: Double
    public let normalizeEnergy: Bool
    public let beamMin: Double
    public let beamMax: Double
    public let maskStyle: WoodgrainMaskStyle
    public let maskStrength: Double
    public let glowStrength: Double
    public let curvature: Double
    public let cornerDimming: Double
    public let rfNoiseStrength: Double
    public let gammaIn: Double
    public let gammaOut: Double

    public init(
        schema: String = WoodgrainCustomPreset.supportedSchema,
        name: String,
        scanlineIntensity: Double = 0.72,
        scanlineSharpness: Double = 0.55,
        normalizeEnergy: Bool = true,
        beamMin: Double = 0.65,
        beamMax: Double = 1.0,
        maskStyle: WoodgrainMaskStyle = .slotMask,
        maskStrength: Double = 0.42,
        glowStrength: Double = 0.18,
        curvature: Double = 0.03,
        cornerDimming: Double = 0.15,
        rfNoiseStrength: Double = 0.0,
        gammaIn: Double = 2.4,
        gammaOut: Double = 2.2
    ) {
        self.schema = schema
        self.name = Self.sanitizeName(name)
        self.scanlineIntensity = Self.clamp(scanlineIntensity, min: 0.0, max: 1.0, fallback: 0.72)
        self.scanlineSharpness = Self.clamp(scanlineSharpness, min: 0.0, max: 1.0, fallback: 0.55)
        self.normalizeEnergy = normalizeEnergy
        let bMin = Self.clamp(beamMin, min: 0.25, max: 1.0, fallback: 0.65)
        let bMax = Self.clamp(beamMax, min: bMin, max: 1.5, fallback: 1.0)
        self.beamMin = bMin
        self.beamMax = bMax
        self.maskStyle = maskStyle
        self.maskStrength = Self.clamp(maskStrength, min: 0.0, max: 1.0, fallback: 0.42)
        self.glowStrength = Self.clamp(glowStrength, min: 0.0, max: 0.65, fallback: 0.18)
        self.curvature = Self.clamp(curvature, min: 0.0, max: 0.15, fallback: 0.03)
        self.cornerDimming = Self.clamp(cornerDimming, min: 0.0, max: 0.5, fallback: 0.15)
        self.rfNoiseStrength = Self.clamp(rfNoiseStrength, min: 0.0, max: 0.25, fallback: 0.0)
        self.gammaIn = Self.clamp(gammaIn, min: 1.8, max: 2.8, fallback: 2.4)
        self.gammaOut = Self.clamp(gammaOut, min: 1.8, max: 2.6, fallback: 2.2)
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, lower), upper)
    }

    private static func sanitizeName(_ raw: String) -> String {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { !$0.isNewline }
        let limited = String(trimmed.prefix(48))
        return limited.isEmpty ? "Custom CRT" : limited
    }
}

/// Errors thrown when importing a Woodgrain CRT JSON preset.
public enum WoodgrainPresetCodecError: Error, LocalizedError, Equatable, Sendable {
    case payloadTooLarge(bytes: Int, maxBytes: Int)
    case emptyPayload
    case invalidJSON(String)
    case unsupportedSchema(String?)

    public var errorDescription: String? {
        switch self {
        case let .payloadTooLarge(bytes, maxBytes):
            return "Preset JSON is too large (\(bytes) bytes; max \(maxBytes) bytes)."
        case .emptyPayload:
            return "Preset JSON is empty."
        case let .invalidJSON(detail):
            return "Preset JSON could not be decoded: \(detail)"
        case let .unsupportedSchema(found):
            return "Unsupported preset schema '\(found ?? "missing")' (expected '\(WoodgrainCustomPreset.supportedSchema)')."
        }
    }
}

/// Validated, data-only JSON codec for importing/exporting Woodgrain CRT presets.
public enum WoodgrainPresetCodec {
    /// Hard upper bound on imported preset payload size (32 KB) to prevent memory abuse.
    public static let maxPayloadBytes = 32 * 1024

    private struct RawPresetPayload: Decodable {
        let schema: String?
        let name: String?
        let scanlineIntensity: Double?
        let scanlineSharpness: Double?
        let normalizeEnergy: Bool?
        let beamMin: Double?
        let beamMax: Double?
        let maskStyle: WoodgrainMaskStyle?
        let maskStrength: Double?
        let glowStrength: Double?
        let curvature: Double?
        let cornerDimming: Double?
        let rfNoiseStrength: Double?
        let gammaIn: Double?
        let gammaOut: Double?
    }

    /// Decodes, validates schema, enforces size limits, and clamps all fields.
    public static func decode(_ data: Data) throws -> WoodgrainCustomPreset {
        guard !data.isEmpty else {
            throw WoodgrainPresetCodecError.emptyPayload
        }
        guard data.count <= maxPayloadBytes else {
            throw WoodgrainPresetCodecError.payloadTooLarge(bytes: data.count, maxBytes: maxPayloadBytes)
        }
        let raw: RawPresetPayload
        do {
            raw = try JSONDecoder().decode(RawPresetPayload.self, from: data)
        } catch {
            throw WoodgrainPresetCodecError.invalidJSON(error.localizedDescription)
        }
        guard raw.schema == WoodgrainCustomPreset.supportedSchema else {
            throw WoodgrainPresetCodecError.unsupportedSchema(raw.schema)
        }
        return WoodgrainCustomPreset(
            schema: WoodgrainCustomPreset.supportedSchema,
            name: raw.name ?? "Custom CRT",
            scanlineIntensity: raw.scanlineIntensity ?? 0.72,
            scanlineSharpness: raw.scanlineSharpness ?? 0.55,
            normalizeEnergy: raw.normalizeEnergy ?? true,
            beamMin: raw.beamMin ?? 0.65,
            beamMax: raw.beamMax ?? 1.0,
            maskStyle: raw.maskStyle ?? .slotMask,
            maskStrength: raw.maskStrength ?? 0.42,
            glowStrength: raw.glowStrength ?? 0.18,
            curvature: raw.curvature ?? 0.03,
            cornerDimming: raw.cornerDimming ?? 0.15,
            rfNoiseStrength: raw.rfNoiseStrength ?? 0.0,
            gammaIn: raw.gammaIn ?? 2.4,
            gammaOut: raw.gammaOut ?? 2.2
        )
    }

    /// Convenience UTF-8 string decoder.
    public static func decode(_ jsonString: String) throws -> WoodgrainCustomPreset {
        try decode(Data(jsonString.utf8))
    }

    /// Encodes a validated preset into canonical pretty-printed JSON.
    public static func encode(_ preset: WoodgrainCustomPreset) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(preset)
    }
}
