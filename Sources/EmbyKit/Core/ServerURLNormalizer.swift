import Foundation

/// Turns whatever a person types into the "Server" field into the server URLs worth trying, so nobody has to type
/// `http://` or `https://`.
///
/// - `192.168.1.244:9096`, `emby.local`, `localhost`, a one-word host like `nas`, and anything on port 8096 / 9096
///   try `http://` first, then `https://`.
/// - `emby.example.org` (a public name) tries `https://` first, then `http://`.
/// - A typed scheme is respected exactly (one candidate, no guessing).
public enum ServerURLNormalizer {
    /// Ordered URLs to try, best guess first. Empty when the input can't be a server address.
    public static func candidates(from input: String) -> [URL] {
        var raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        raw = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>"))
        guard !raw.isEmpty, !raw.contains(" ") else { return [] }

        if let range = raw.range(of: "://") {
            let scheme = raw[raw.startIndex..<range.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https",
                  let url = clean(URL(string: String(scheme) + "://" + raw[range.upperBound...])) else { return [] }
            return [url]
        }
        if raw.hasPrefix("//") { raw.removeFirst(2) }

        // Parse as http first; the scheme is swapped per candidate below.
        guard let parsed = URL(string: "http://" + raw), let host = parsed.host, isValidHost(host) else { return [] }
        let httpFirst = prefersHTTP(host: host, port: parsed.port)
        let order = httpFirst ? ["http", "https"] : ["https", "http"]
        return order.compactMap { scheme in
            clean(URL(string: scheme + "://" + raw))
        }
    }

    /// The single best-guess URL (first candidate), or nil when the input isn't usable.
    public static func bestGuess(from input: String) -> URL? {
        candidates(from: input).first
    }

    /// True for hosts that live on the local network: RFC1918 / loopback / link-local IPs, `.local`-style names,
    /// `localhost`, and single-label hostnames.
    public static func isLocalHost(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if h == "localhost" || h == "::1" { return true }
        if let octets = ipv4Octets(h) {
            switch (octets[0], octets[1]) {
            case (10, _), (127, _), (192, 168), (169, 254): return true
            case (172, 16...31): return true
            default: return false
            }
        }
        if h.contains(":") { // IPv6 literal: ULA fc00::/7 and link-local fe80::/10
            return h.hasPrefix("fc") || h.hasPrefix("fd") || h.hasPrefix("fe80")
        }
        for suffix in [".local", ".lan", ".home", ".internal", ".localdomain", ".home.arpa"] where h.hasSuffix(suffix) {
            return true
        }
        return !h.contains(".")
    }

    static func prefersHTTP(host: String, port: Int?) -> Bool {
        if let port {
            if port == 443 || port == 8920 { return false }
            if port == 80 || port == 8096 || port == 9096 { return true }
        }
        if isLocalHost(host) { return true }
        // A bare public IP never has a matching TLS certificate.
        return ipv4Octets(host) != nil
    }

    private static func ipv4Octets(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let nums = parts.compactMap { Int($0) }
        guard nums.count == 4, nums.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return nums
    }

    private static func isValidHost(_ host: String) -> Bool {
        let h = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !h.isEmpty else { return false }
        if h.contains(":") { return true }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")
        return h.unicodeScalars.allSatisfy { allowed.contains($0) } && !h.hasPrefix(".") && !h.hasSuffix(".")
    }

    /// Lower-cases nothing the user typed except the scheme, drops trailing slashes, rejects non-http(s) results.
    private static func clean(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, isValidHost(host) else { return nil }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text)
    }
}

extension EmbyClient {
    /// Cheap reachability probe used to pick between candidate schemes: fetches `/emby/System/Info/Public` with a short timeout.
    public func probePublicSystemInfo(timeout: TimeInterval = 5) async throws -> PublicSystemInfo {
        let request = try makeRequest(path: "/emby/System/Info/Public", requiresAuth: false, timeout: timeout)
        return try await sendAndDecode(PublicSystemInfo.self, request: request)
    }
}
