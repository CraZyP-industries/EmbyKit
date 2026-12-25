import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - URL builder

/// Builds Emby WebSocket URLs from an HTTP(S) server base URL.
public enum EmbyWebSocketURL: Sendable {
    /// Derives `ws`/`wss` from `baseURL` and appends `/embywebsocket?api_key=&deviceId=`.
    public static func make(baseURL: URL, apiKey: String, deviceId: String) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch components.scheme?.lowercased() {
        case "https", "wss":
            components.scheme = "wss"
        case "http", "ws":
            components.scheme = "ws"
        default:
            return nil
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if path.lowercased().hasSuffix("/embywebsocket") {
            components.path = path
        } else {
            components.path = path + "/embywebsocket"
        }
        components.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "deviceId", value: deviceId)
        ]
        components.fragment = nil
        return components.url
    }

    /// Convenience using a `ServerConnection` and access token.
    public static func make(connection: ServerConnection, apiKey: String) -> URL? {
        make(baseURL: connection.baseURL, apiKey: apiKey, deviceId: connection.deviceId)
    }
}

// MARK: - Reconnect policy

/// Exponential backoff used when the Emby WebSocket drops.
public struct EmbyWebSocketReconnectPolicy: Sendable, Equatable {
    public var initialDelay: TimeInterval
    public var maxDelay: TimeInterval
    public var multiplier: Double

    public init(
        initialDelay: TimeInterval = 1,
        maxDelay: TimeInterval = 30,
        multiplier: Double = 2
    ) {
        self.initialDelay = max(0, initialDelay)
        self.maxDelay = max(self.initialDelay, maxDelay)
        self.multiplier = max(1, multiplier)
    }

    public static let `default` = EmbyWebSocketReconnectPolicy()

    /// Delay before reconnect attempt `attempt` (0-based).
    public func delay(forAttempt attempt: Int) -> TimeInterval {
        let exponent = max(0, attempt)
        let raw = initialDelay * pow(multiplier, Double(exponent))
        return min(maxDelay, raw)
    }
}

// MARK: - Events

/// Typed Emby WebSocket envelope (`MessageType` + `Data`).
public enum EmbyWebSocketEvent: Sendable, Equatable {
    case play(EmbyPlayRequest)
    case playstate(EmbyPlaystateRequest)
    case generalCommand(EmbyGeneralCommand)
    case userDataChanged
    case sessions([EmbySessionInfo])
    case forceKeepAlive(seconds: Int)
    case keepAlive
    case serverRestarting
    case serverShuttingDown
    case unknown(type: String, rawJSON: String)
}

/// Cross-platform parser for Emby WebSocket JSON envelopes.
public enum EmbyWebSocketMessageParser: Sendable {
    public static func parse(_ data: Data) -> EmbyWebSocketEvent {
        let rawJSON = String(data: data, encoding: .utf8) ?? ""
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unknown(type: "", rawJSON: rawJSON)
        }
        return parse(object: object, rawJSON: rawJSON)
    }

    public static func parse(_ text: String) -> EmbyWebSocketEvent {
        parse(Data(text.utf8))
    }

    static func parse(object: [String: Any], rawJSON: String) -> EmbyWebSocketEvent {
        let type = (object["MessageType"] as? String) ?? ""
        let payload = object["Data"]
        let decoder = EmbyJSON.makeDecoder()

        switch type {
        case "Play":
            if let request = decode(EmbyPlayRequest.self, from: payload, decoder: decoder) {
                return .play(request)
            }
        case "Playstate":
            if let request = decode(EmbyPlaystateRequest.self, from: payload, decoder: decoder) {
                return .playstate(request)
            }
        case "GeneralCommand":
            if let command = decode(EmbyGeneralCommand.self, from: payload, decoder: decoder) {
                return .generalCommand(command)
            }
        case "UserDataChanged":
            return .userDataChanged
        case "Sessions":
            if let sessions = decode([EmbySessionInfo].self, from: payload, decoder: decoder) {
                return .sessions(sessions)
            }
            return .sessions([])
        case "ForceKeepAlive":
            return .forceKeepAlive(seconds: keepAliveSeconds(from: payload))
        case "KeepAlive":
            return .keepAlive
        case "ServerRestarting":
            return .serverRestarting
        case "ServerShuttingDown":
            return .serverShuttingDown
        default:
            break
        }
        return .unknown(type: type, rawJSON: rawJSON)
    }

    /// JSON text for an outbound KeepAlive ping.
    public static let keepAliveJSON = #"{"MessageType":"KeepAlive"}"#

    private static func decode<T: Decodable>(_ type: T.Type, from payload: Any?, decoder: JSONDecoder) -> T? {
        guard let payload, !(payload is NSNull) else { return nil }
        guard JSONSerialization.isValidJSONObject(payload) || payload is [Any] else {
            if let string = payload as? String, let data = string.data(using: .utf8) {
                return try? decoder.decode(T.self, from: data)
            }
            return nil
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    static func keepAliveSeconds(from payload: Any?) -> Int {
        if let value = payload as? Int { return max(1, value) }
        if let value = payload as? Double { return max(1, Int(value)) }
        if let value = payload as? NSNumber { return max(1, value.intValue) }
        if let string = payload as? String {
            let parts = string.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if let last = parts.last { return max(1, last) }
            if let value = Int(string) { return max(1, value) }
        }
        return 60
    }
}

// MARK: - Client

/// Actor-isolated Emby WebSocket client with keepalive and reconnect.
///
/// Live sockets use `URLSessionWebSocketTask` on Apple platforms. Linux builds keep the URL builder,
/// parser, and reconnect policy; `connect()` reports that the live transport is unavailable.
public actor EmbyWebSocketClient {
    public let connection: ServerConnection
    public let session: AuthSession
    public let reconnectPolicy: EmbyWebSocketReconnectPolicy

    /// Parsed inbound events. Subscribe before calling `connect()`.
    nonisolated public let events: AsyncStream<EmbyWebSocketEvent>

    private let continuation: AsyncStream<EmbyWebSocketEvent>.Continuation
    private var shouldRun = false
    private var reconnectAttempt = 0
    private var keepAliveSeconds = 30
    private var loopTask: Task<Void, Never>?
    private var keepAliveTask: Task<Void, Never>?

    #if canImport(Darwin)
    private var socket: URLSessionWebSocketTask?
    private let urlSession: URLSession
    #endif

    public init(
        connection: ServerConnection,
        session: AuthSession,
        reconnectPolicy: EmbyWebSocketReconnectPolicy = .default,
        urlSession: URLSession = .shared
    ) {
        self.connection = connection
        self.session = session
        self.reconnectPolicy = reconnectPolicy
        #if canImport(Darwin)
        self.urlSession = urlSession
        #else
        _ = urlSession
        #endif

        var captured: AsyncStream<EmbyWebSocketEvent>.Continuation!
        self.events = AsyncStream { continuation in
            captured = continuation
        }
        self.continuation = captured
    }

    deinit {
        continuation.finish()
    }

    /// Connects (or reconnects) and starts the receive / keepalive loops.
    public func connect() async throws {
        guard let url = EmbyWebSocketURL.make(connection: connection, apiKey: session.accessToken) else {
            throw EmbyClientError.invalidURL("embywebsocket")
        }
        #if canImport(Darwin)
        shouldRun = true
        reconnectAttempt = 0
        loopTask?.cancel()
        loopTask = Task { await self.runLoop(url: url) }
        #else
        _ = url
        throw EmbyClientError.networkError("WebSocket transport requires Apple platforms.")
        #endif
    }

    /// Stops reconnecting, cancels keepalive, and closes the socket.
    public func disconnect() {
        shouldRun = false
        loopTask?.cancel()
        loopTask = nil
        keepAliveTask?.cancel()
        keepAliveTask = nil
        #if canImport(Darwin)
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        #endif
    }

    private func runLoop(url: URL) async {
        while shouldRun && !Task.isCancelled {
            do {
                try await openAndReceive(url: url)
                reconnectAttempt = 0
            } catch {
                if !shouldRun || Task.isCancelled { break }
            }
            guard shouldRun && !Task.isCancelled else { break }
            let delay = reconnectPolicy.delay(forAttempt: reconnectAttempt)
            reconnectAttempt += 1
            let nanos = UInt64(delay * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
        }
        keepAliveTask?.cancel()
        keepAliveTask = nil
    }

    private func openAndReceive(url: URL) async throws {
        #if canImport(Darwin)
        socket?.cancel(with: .goingAway, reason: nil)
        let task = urlSession.webSocketTask(with: url)
        socket = task
        task.resume()
        startKeepAlive()
        try await receiveLoop(task: task)
        #else
        throw EmbyClientError.networkError("WebSocket transport requires Apple platforms.")
        #endif
    }

    private func startKeepAlive() {
        keepAliveTask?.cancel()
        keepAliveTask = Task { await self.keepAliveLoop() }
    }

    private func keepAliveLoop() async {
        while shouldRun && !Task.isCancelled {
            let interval = max(5, keepAliveSeconds / 2)
            let nanos = UInt64(Double(interval) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard shouldRun && !Task.isCancelled else { break }
            await sendKeepAlive()
        }
    }

    private func sendKeepAlive() async {
        #if canImport(Darwin)
        guard let socket else { return }
        do {
            try await socket.send(.string(EmbyWebSocketMessageParser.keepAliveJSON))
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                socket.sendPing { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        } catch {
            socket.cancel(with: .goingAway, reason: nil)
        }
        #endif
    }

    #if canImport(Darwin)
    private func receiveLoop(task: URLSessionWebSocketTask) async throws {
        while shouldRun && !Task.isCancelled {
            let message = try await task.receive()
            let event: EmbyWebSocketEvent
            switch message {
            case .string(let text):
                event = EmbyWebSocketMessageParser.parse(text)
            case .data(let data):
                event = EmbyWebSocketMessageParser.parse(data)
            @unknown default:
                continue
            }
            if case .forceKeepAlive(let seconds) = event {
                keepAliveSeconds = max(1, seconds)
            }
            continuation.yield(event)
        }
    }
    #endif
}
