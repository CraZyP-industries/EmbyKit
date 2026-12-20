import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Minimal HTTP response wrapper used by `HTTPTransport`.
public struct HTTPResponseData: Sendable, Equatable {
    public let data: Data
    public let statusCode: Int
    public let headers: [String: String]

    public init(data: Data, statusCode: Int, headers: [String: String] = [:]) {
        self.data = data
        self.statusCode = statusCode
        self.headers = headers
    }
}

/// Mockable HTTP transport abstraction for unit testing and custom networking.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponseData
}

/// Default `URLSession`-backed HTTP transport.
public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponseData {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw EmbyClientError.invalidResponse
            }
            var normalizedHeaders: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let k = key as? String, let v = value as? String {
                    normalizedHeaders[k] = v
                }
            }
            return HTTPResponseData(
                data: data,
                statusCode: http.statusCode,
                headers: normalizedHeaders
            )
        } catch let error as EmbyClientError {
            throw error
        } catch {
            throw EmbyClientError.networkError(error.localizedDescription)
        }
    }
}

/// Shared JSON decoder configured for Emby & .NET ServiceStack ISO-8601 UTC timestamps,
/// including 7-digit fractional seconds (e.g. `2026-12-20T18:53:36.2896334Z`).
public enum EmbyJSON {
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = parseISO8601Date(raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unrecognized ISO-8601 date string: \(raw)"
            )
        }
        return decoder
    }

    public static func parseISO8601Date(_ raw: String) -> Date? {
        let normalized = normalizeFractionalSeconds(raw)

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: normalized) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let date = standard.date(from: normalized) {
            return date
        }

        return nil
    }

    /// Truncates >3 fractional second digits to 3 digits so Apple Foundation and Linux
    /// `ISO8601DateFormatter` parse .NET 7-digit tick timestamps consistently.
    private static func normalizeFractionalSeconds(_ input: String) -> String {
        guard let dotIndex = input.firstIndex(of: ".") else {
            return input
        }
        let afterDot = input.index(after: dotIndex)
        var fracEnd = afterDot
        while fracEnd < input.endIndex, input[fracEnd].isNumber {
            fracEnd = input.index(after: fracEnd)
        }
        let fracPart = input[afterDot..<fracEnd]
        guard fracPart.count > 3 else {
            return input
        }
        let prefix = input[..<afterDot]
        let trimmedFrac = fracPart.prefix(3)
        let suffix = input[fracEnd...]
        return "\(prefix)\(trimmedFrac)\(suffix)"
    }
}
