import Foundation

enum WebSearchKeyStore {
    static func hasKey(for provider: WebSearchProviderKind) -> Bool {
        guard let account = provider.keychainAccount else { return true }
        return !(KeychainStore.value(account: account) ?? "").isEmpty
    }

    static func load(for provider: WebSearchProviderKind) -> String? {
        guard let account = provider.keychainAccount else { return nil }
        return KeychainStore.value(account: account)
    }

    static func save(_ key: String, for provider: WebSearchProviderKind) throws {
        guard let account = provider.keychainAccount else { return }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { KeychainStore.delete(account: account) }
        else { try KeychainStore.set(trimmed, account: account) }
    }

    static func delete(for provider: WebSearchProviderKind) {
        guard let account = provider.keychainAccount else { return }
        KeychainStore.delete(account: account)
    }
}

struct WebSearchService {
    let provider: WebSearchProviderKind
    var session: URLSession = .shared

    func search(query: String, limit: Int = 5) async throws -> [AgentCitation] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw AgentError.invalidArguments("Search query cannot be empty.") }
        let count = max(1, min(limit, 10))
        var request: URLRequest
        switch provider {
        case .duckDuckGo:
            request = try duckDuckGoRequest(query: cleaned)
        case .brave:
            request = try braveRequest(query: cleaned, count: count)
        case .tavily:
            request = try tavilyRequest(query: cleaned, count: count)
        }
        request.timeoutInterval = 25
        request.setValue("MacPilotDesktop/1.0 (macOS; local assistant)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data.prefix(400), encoding: .utf8) ?? ""
            throw AgentError.toolFailed("\(provider.label) returned HTTP \(http.statusCode). \(detail)")
        }
        let results: [AgentCitation]
        switch provider {
        case .duckDuckGo:
            let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            results = WebSearchParser.duckDuckGoResults(from: html, limit: count)
            if results.isEmpty {
                throw AgentError.noResults("DuckDuckGo returned no parseable results. Try a more specific query or configure Brave/Tavily in Settings.")
            }
        case .brave:
            results = try WebSearchParser.braveResults(from: data, limit: count)
        case .tavily:
            results = try WebSearchParser.tavilyResults(from: data, limit: count)
        }
        return results
    }

    private func duckDuckGoRequest(query: String) throws -> URLRequest {
        var components = URLComponents(string: "https://html.duckduckgo.com/html/")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components?.url else { throw NetworkError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        return request
    }

    private func braveRequest(query: String, count: Int) throws -> URLRequest {
        guard let key = WebSearchKeyStore.load(for: .brave), !key.isEmpty else {
            throw AgentError.missingCredential("Add a Brave Search API key in Settings → MacPilot Agent to use Brave search.")
        }
        var components = URLComponents(string: "https://api.search.brave.com/res/v1/web/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "count", value: String(count)),
            URLQueryItem(name: "search_lang", value: "en")
        ]
        guard let url = components?.url else { throw NetworkError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "X-Subscription-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func tavilyRequest(query: String, count: Int) throws -> URLRequest {
        guard let key = WebSearchKeyStore.load(for: .tavily), !key.isEmpty else {
            throw AgentError.missingCredential("Add a Tavily API key in Settings → MacPilot Agent to use Tavily search.")
        }
        guard let url = URL(string: "https://api.tavily.com/search") else { throw NetworkError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "api_key": key,
            "query": query,
            "max_results": count,
            "search_depth": "basic"
        ])
        return request
    }
}

enum WebSearchParser {
    private struct BraveEnvelope: Decodable {
        struct Web: Decodable { let results: [BraveResult]? }
        struct BraveResult: Decodable {
            let title: String?
            let url: String?
            let description: String?
        }
        let web: Web?
    }

    private struct TavilyEnvelope: Decodable {
        struct Result: Decodable {
            let title: String?
            let url: String?
            let content: String?
        }
        let results: [Result]?
    }

    static func duckDuckGoResults(from html: String, limit: Int) -> [AgentCitation] {
        let anchorPattern = "<a[^>]*class=\"[^\"]*result__a[^\"]*\"[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>"
        let snippetPattern = "(?:class=\"[^\"]*result__snippet[^\"]*\"[^>]*>)(.*?)(?:</a>|</div>)"
        let anchors = matches(pattern: anchorPattern, in: html)
        let snippets = matches(pattern: snippetPattern, in: html)
        var seen = Set<String>()
        var results: [AgentCitation] = []
        for (index, anchor) in anchors.enumerated() where anchor.count >= 2 {
            guard let url = normalizedDuckDuckGoURL(anchor[0]) else { continue }
            guard seen.insert(url).inserted else { continue }
            let title = HTMLTextExtractor.stripHTML(anchor[1])
            guard !title.isEmpty else { continue }
            let snippet: String
            if index < snippets.count, let raw = snippets[index].first {
                snippet = HTMLTextExtractor.stripHTML(raw)
            } else {
                snippet = ""
            }
            results.append(AgentCitation(title: title, url: url, snippet: snippet))
            if results.count >= limit { break }
        }
        return results
    }

    static func braveResults(from data: Data, limit: Int) throws -> [AgentCitation] {
        let envelope: BraveEnvelope
        do { envelope = try JSONDecoder().decode(BraveEnvelope.self, from: data) }
        catch { throw AgentError.toolFailed("Could not parse Brave results: \(error.localizedDescription)") }
        return (envelope.web?.results ?? []).compactMap { item in
            guard let title = item.title, let url = item.url, !title.isEmpty, !url.isEmpty else { return nil }
            return AgentCitation(
                title: HTMLTextExtractor.stripHTML(title),
                url: url,
                snippet: HTMLTextExtractor.stripHTML(item.description ?? "")
            )
        }.prefix(limit).map { $0 }
    }

    static func tavilyResults(from data: Data, limit: Int) throws -> [AgentCitation] {
        let envelope: TavilyEnvelope
        do { envelope = try JSONDecoder().decode(TavilyEnvelope.self, from: data) }
        catch { throw AgentError.toolFailed("Could not parse Tavily results: \(error.localizedDescription)") }
        return (envelope.results ?? []).compactMap { item in
            guard let title = item.title, let url = item.url, !title.isEmpty, !url.isEmpty else { return nil }
            return AgentCitation(title: title, url: url, snippet: item.content ?? "")
        }.prefix(limit).map { $0 }
    }

    private static func matches(pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let nsText = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).map { match in
            (1..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : nsText.substring(with: range)
            }
        }
    }

    private static func normalizedDuckDuckGoURL(_ raw: String) -> String? {
        var value = HTMLTextExtractor.decodeEntities(raw)
        if value.hasPrefix("//") { value = "https:" + value }
        if value.hasPrefix("/") { value = "https://duckduckgo.com" + value }
        guard let components = URLComponents(string: value) else { return nil }
        if let target = components.queryItems?.first(where: { $0.name == "uddg" })?.value,
           let decoded = target.removingPercentEncoding,
           let url = URL(string: decoded),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url.absoluteString
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return components.url?.absoluteString
    }
}

enum URLSafetyValidator {
    static func isSafePublicWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let rawHost = url.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawHost.isEmpty else {
            return false
        }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host == "0.0.0.0" || host == "::1" || host == "::" {
            return false
        }
        if isPrivateOrReservedIPLiteral(host) {
            return false
        }
        return !resolvesToPrivateOrReservedIP(host)
    }

    static func isLoopbackHost(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return normalized == "127.0.0.1" || normalized == "localhost" || normalized == "::1"
    }

    static func isPrivateOrReservedIPLiteral(_ host: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            return isBlockedIPv4(UInt32(bigEndian: v4.s_addr))
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            return isBlockedIPv6(v6)
        }
        return false
    }

    private static func resolvesToPrivateOrReservedIP(_ host: String) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return true
        }
        defer { freeaddrinfo(first) }
        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let current = ptr {
            if let addr = current.pointee.ai_addr {
                if addr.pointee.sa_family == UInt8(AF_INET) {
                    let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    if isBlockedIPv4(UInt32(bigEndian: sin.sin_addr.s_addr)) { return true }
                } else if addr.pointee.sa_family == UInt8(AF_INET6) {
                    let sin6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                    if isBlockedIPv6(sin6.sin6_addr) { return true }
                }
            }
            ptr = current.pointee.ai_next
        }
        return false
    }

    private static func isBlockedIPv4(_ addr: UInt32) -> Bool {
        let a = (addr >> 24) & 0xFF
        let b = (addr >> 16) & 0xFF
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 100 && (64...127).contains(b) { return true }          // CGNAT
        if a == 169 && b == 254 { return true }                         // Link-local / Cloud metadata
        if a == 172 && (16...31).contains(b) { return true }            // RFC1918
        if a == 192 && b == 168 { return true }                         // RFC1918
        if a >= 224 { return true }                                     // Multicast / reserved
        return false
    }

    private static func isBlockedIPv6(_ addr: in6_addr) -> Bool {
        let bytes = withUnsafeBytes(of: addr) { Array($0) }
        guard bytes.count == 16 else { return true }
        let allZero = bytes.dropLast().allSatisfy { $0 == 0 }
        if allZero && (bytes[15] == 0 || bytes[15] == 1) { return true } // :: or ::1
        if (bytes[0] & 0xFE) == 0xFC { return true }                     // ULA fc00::/7
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true } // fe80::/10 link-local
        if bytes[0] == 0xFF { return true }                              // Multicast ff00::/8
        if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8 { return true } // Documentation 2001:db8::/32
        if bytes[0...9].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
            let mapped = (UInt32(bytes[12]) << 24) | (UInt32(bytes[13]) << 16) | (UInt32(bytes[14]) << 8) | UInt32(bytes[15])
            return isBlockedIPv4(mapped)
        }
        return false
    }
}

private final class PublicRedirectGuardDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, URLSafetyValidator.isSafePublicWebURL(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

struct WebPageService {
    var session: URLSession = .shared

    func read(urlString: String, maxCharacters: Int = 14_000) async throws -> String {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw AgentError.invalidArguments("Only complete http:// or https:// URLs can be read.")
        }
        guard URLSafetyValidator.isSafePublicWebURL(url) else {
            throw AgentError.blockedPath("Private, loopback, and link-local network addresses are blocked for security.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("MacPilotDesktop/1.0 (macOS; local assistant)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,text/plain,application/json;q=0.8", forHTTPHeaderField: "Accept")
        let guardedSession: URLSession
        let ownsSession: Bool
        if session === URLSession.shared {
            guardedSession = URLSession(configuration: .ephemeral, delegate: PublicRedirectGuardDelegate(), delegateQueue: nil)
            ownsSession = true
        } else {
            guardedSession = session
            ownsSession = false
        }
        defer { if ownsSession { guardedSession.invalidateAndCancel() } }
        let (data, response) = try await guardedSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw AgentError.toolFailed("The page returned HTTP \(http.statusCode).")
        }
        guard data.count <= 4_000_000 else {
            throw AgentError.toolFailed("The page is too large to read safely (over 4 MB).")
        }
        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let text: String
        if contentType.contains("text/html") || contentType.contains("application/xhtml") || raw.lowercased().contains("<html") {
            text = HTMLTextExtractor.readableText(from: raw)
        } else if contentType.contains("text/plain") || contentType.contains("json") || contentType.contains("xml") || contentType.isEmpty {
            text = raw
        } else {
            throw AgentError.toolFailed("Unsupported page type: \(contentType).")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AgentError.toolFailed("The page contained no readable text.") }
        return String(trimmed.prefix(max(500, min(maxCharacters, 40_000))))
    }
}

enum HTMLTextExtractor {
    static func readableText(from html: String) -> String {
        var text = html
        text = replacing(pattern: "<script[^>]*>.*?</script>", in: text, with: " ")
        text = replacing(pattern: "<style[^>]*>.*?</style>", in: text, with: " ")
        text = replacing(pattern: "<noscript[^>]*>.*?</noscript>", in: text, with: " ")
        text = replacing(pattern: "<svg[^>]*>.*?</svg>", in: text, with: " ")
        text = replacing(pattern: "<(?:br|/p|/div|/li|/h[1-6]|/tr|/section|/article)[^>]*>", in: text, with: "\n")
        text = replacing(pattern: "<[^>]+>", in: text, with: " ")
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines).map { line in
            line.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        }.filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func stripHTML(_ html: String) -> String {
        readableText(from: html).replacingOccurrences(of: "\n", with: " ")
    }

    static func decodeEntities(_ input: String) -> String {
        var text = input
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&hellip;", "…"), ("&mdash;", "—"), ("&ndash;", "–"),
            ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"),
            ("&copy;", "©"), ("&trade;", "™")
        ]
        for (entity, replacement) in named {
            text = text.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") else { return text }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() where match.numberOfRanges == 2 {
            let token = nsText.substring(with: match.range(at: 1))
            let value: UInt32?
            if token.lowercased().hasPrefix("x") {
                value = UInt32(token.dropFirst(), radix: 16)
            } else {
                value = UInt32(token)
            }
            guard let value, let scalar = UnicodeScalar(value) else { continue }
            text = (text as NSString).replacingCharacters(in: match.range, with: String(scalar))
        }
        return text
    }

    private static func replacing(pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}
