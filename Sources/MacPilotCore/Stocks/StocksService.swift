import Foundation

protocol MarketDataProviding {
    func quotes(for symbols: [String]) async throws -> [StockQuote]
}

struct StooqMarketProvider: MarketDataProviding {
    let client: NetworkClient

    init(client: NetworkClient = NetworkClient()) {
        self.client = client
    }

    func quotes(for symbols: [String]) async throws -> [StockQuote] {
        let fetched = await withTaskGroup(of: Result<StockQuote, Error>.self) { group in
            for symbol in symbols.prefix(12) {
                group.addTask {
                    do { return .success(try await quote(for: symbol)) }
                    catch { return .failure(error) }
                }
            }
            var quotes: [StockQuote] = []
            var firstError: Error?
            for await result in group {
                switch result {
                case .success(let quote): quotes.append(quote)
                case .failure(let error): if firstError == nil { firstError = error }
                }
            }
            return (quotes, firstError)
        }
        if fetched.0.isEmpty, let firstError = fetched.1 { throw firstError }
        guard !fetched.0.isEmpty else { throw StockParseError.emptyCSV }
        let quotes = fetched.0
        let order = Dictionary(uniqueKeysWithValues: symbols.enumerated().map { ($0.element.uppercased(), $0.offset) })
        return quotes.sorted { (order[$0.symbol] ?? .max) < (order[$1.symbol] ?? .max) }
    }

    private func quote(for symbol: String) async throws -> StockQuote {
        let providerSymbol = StockSymbolName.stooqSymbol(symbol)
        guard let currentURL = URL(string: "https://stooq.com/q/l/?s=\(providerSymbol)&f=sd2t2ohlcv&h&e=csv") else {
            throw NetworkError.invalidURL
        }
        var currentRequest = URLRequest(url: currentURL)
        currentRequest.timeoutInterval = 15
        let (currentData, _) = try await client.data(for: currentRequest)
        guard let currentCSV = String(data: currentData, encoding: .utf8) else {
            throw StockParseError.malformed("Response was not UTF-8")
        }
        var quote = try StooqCSV.latestQuote(from: currentCSV, requestedSymbol: symbol)

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(identifier: "America/New_York")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let end = Date()
        let start = end.addingTimeInterval(-21 * 86_400)
        guard let historyURL = URL(string: "https://stooq.com/q/d/l/?s=\(providerSymbol)&i=d&d1=\(dayFormatter.string(from: start))&d2=\(dayFormatter.string(from: end))") else {
            return quote
        }
        var historyRequest = URLRequest(url: historyURL)
        historyRequest.timeoutInterval = 15
        if let (historyData, _) = try? await client.data(for: historyRequest),
           let historyCSV = String(data: historyData, encoding: .utf8),
           let previous = try? StooqCSV.previousClose(from: historyCSV) {
            quote.previousClose = previous
        }
        return quote
    }
}

struct YahooFinanceMarketProvider: MarketDataProviding {
    let client: NetworkClient

    init(client: NetworkClient = NetworkClient()) {
        self.client = client
    }

    func quotes(for symbols: [String]) async throws -> [StockQuote] {
        let fetched = await withTaskGroup(of: Result<StockQuote, Error>.self) { group in
            for symbol in symbols.prefix(12) {
                group.addTask {
                    do { return .success(try await quote(for: symbol)) }
                    catch { return .failure(error) }
                }
            }
            var quotes: [StockQuote] = []
            var firstError: Error?
            for await result in group {
                switch result {
                case .success(let quote): if quote.isRenderable { quotes.append(quote) }
                case .failure(let error): if firstError == nil { firstError = error }
                }
            }
            return (quotes, firstError)
        }
        if fetched.0.isEmpty, let firstError = fetched.1 { throw firstError }
        guard !fetched.0.isEmpty else { throw StockParseError.emptyCSV }
        let quotes = fetched.0
        let order = Dictionary(uniqueKeysWithValues: symbols.enumerated().map { ($0.element.uppercased(), $0.offset) })
        return quotes.sorted { (order[$0.symbol] ?? .max) < (order[$1.symbol] ?? .max) }
    }

    private func quote(for symbol: String) async throws -> StockQuote {
        let providerSymbol = StockSymbolName.yahooSymbol(symbol)
        let encoded = providerSymbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? providerSymbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=1d&range=5d&includePrePost=false") else {
            throw NetworkError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 18
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X) AppleWebKit/605.1.15 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let data = try await client.data(for: request).0
        return try YahooChartParser.quote(from: data, requestedSymbol: symbol)
    }
}

struct FallbackMarketProvider: MarketDataProviding {
    let providers: [MarketDataProviding]

    init(providers: [MarketDataProviding] = [YahooFinanceMarketProvider(), StooqMarketProvider()]) {
        self.providers = providers
    }

    func quotes(for symbols: [String]) async throws -> [StockQuote] {
        var best: [StockQuote] = []
        var lastError: Error?
        for provider in providers {
            do {
                let fetched = try await provider.quotes(for: symbols).filter(\.isRenderable)
                if fetched.count > best.count { best = fetched }
                if fetched.count == symbols.count { return fetched }
            } catch {
                lastError = error
            }
        }
        if !best.isEmpty { return best }
        throw lastError ?? StockParseError.emptyCSV
    }
}

enum YahooChartParser {
    private struct Response: Decodable {
        struct Chart: Decodable {
            struct Result: Decodable {
                struct Meta: Decodable {
                    let symbol: String
                    let shortName: String?
                    let longName: String?
                    let currency: String?
                    let regularMarketPrice: Double?
                    let chartPreviousClose: Double?
                    let previousClose: Double?
                    let regularMarketTime: TimeInterval?
                    let gmtoffset: Int?
                }
                struct Indicators: Decodable {
                    struct Quote: Decodable { let close: [Double?]? }
                    let quote: [Quote]
                }
                let meta: Meta
                let indicators: Indicators?
                let timestamp: [TimeInterval]?
            }
            let result: [Result]?
            let error: ErrorPayload?
        }
        struct ErrorPayload: Decodable {
            let code: String?
            let description: String?
        }
        let chart: Chart
    }

    static func quote(from data: Data, requestedSymbol: String) throws -> StockQuote {
        let response: Response
        do { response = try JSONDecoder().decode(Response.self, from: data) }
        catch { throw StockParseError.malformed("Invalid Yahoo Finance response") }
        if let error = response.chart.error {
            throw StockParseError.malformed(error.description ?? error.code ?? "Unknown provider error")
        }
        guard let result = response.chart.result?.first else {
            throw StockParseError.noQuote(requestedSymbol)
        }
        let closes = (result.indicators?.quote.first?.close ?? []).compactMap { value -> Double? in
            guard let value, value.isFinite, value > 0 else { return nil }
            return value
        }
        let price = result.meta.regularMarketPrice ?? closes.last
        let previous = validPositive(result.meta.previousClose)
            ?? previousClose(from: result, price: price, closes: closes)
            ?? validPositive(result.meta.chartPreviousClose)
        guard let price, let previous, price.isFinite, previous.isFinite, price > 0, previous > 0 else {
            throw StockParseError.noQuote(requestedSymbol)
        }
        let timestamp = result.meta.regularMarketTime.map { Date(timeIntervalSince1970: $0) } ?? Date()
        return StockQuote(
            symbol: requestedSymbol.uppercased(),
            displayName: result.meta.shortName
                ?? result.meta.longName
                ?? StockSymbolName.displayName(for: requestedSymbol),
            price: price,
            previousClose: previous,
            currency: result.meta.currency ?? "USD",
            updatedAt: timestamp,
            isIndex: StockSymbolName.isIndex(requestedSymbol)
        )
    }

    private static func validPositive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    private static func previousClose(
        from result: Response.Chart.Result,
        price: Double?,
        closes: [Double]
    ) -> Double? {
        let rawCloses = result.indicators?.quote.first?.close ?? []
        if let timestamps = result.timestamp, timestamps.count == rawCloses.count, !timestamps.isEmpty {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = result.meta.gmtoffset.flatMap(TimeZone.init(secondsFromGMT:))
                ?? TimeZone(identifier: "America/New_York")
                ?? .current
            let marketTime = result.meta.regularMarketTime.map { Date(timeIntervalSince1970: $0) } ?? Date()
            let marketDay = calendar.startOfDay(for: marketTime)
            var completedClose: Double?
            for (timestamp, close) in zip(timestamps, rawCloses) {
                guard let close = validPositive(close) else { continue }
                let barDay = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
                if barDay < marketDay {
                    completedClose = close
                }
            }
            if let completedClose { return completedClose }
        }

        guard let lastClose = closes.last else { return nil }
        guard closes.count > 1, let price else { return lastClose }
        let relativeGap = abs(lastClose - price) / max(abs(price), 0.000_001)
        return relativeGap <= 0.001 ? closes[closes.count - 2] : lastClose
    }
}

protocol FinancialNewsProviding {
    func news(for symbol: String) async throws -> [FinancialNewsItem]
}

struct YahooFinanceRSSProvider: FinancialNewsProviding {
    let client: NetworkClient

    init(client: NetworkClient = NetworkClient()) {
        self.client = client
    }

    func news(for symbol: String) async throws -> [FinancialNewsItem] {
        guard let url = URL(string: "https://feeds.finance.yahoo.com/rss/2.0/headline?s=\(symbol.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? symbol)&region=US&lang=en-US") else {
            throw NetworkError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, _) = try await client.data(for: request)
        let parser = RSSParser()
        return try parser.parse(data: data)
    }
}

@MainActor
final class StocksService: ObservableObject {
    @Published private(set) var quotes: [StockQuote] = []
    @Published private(set) var news: [FinancialNewsItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var usingCachedData = false
    @Published private(set) var lastUpdated: Date?

    private let marketProvider: MarketDataProviding
    private let newsProvider: FinancialNewsProviding
    private let cache: JSONFileStore<StockSnapshot>
    private var refreshTask: Task<Void, Never>?
    private var queuedSymbols: [String]?
    private var activeSymbols: [String] = []

    init(
        marketProvider: MarketDataProviding = FallbackMarketProvider(),
        newsProvider: FinancialNewsProviding = YahooFinanceRSSProvider(),
        cache: JSONFileStore<StockSnapshot> = JSONFileStore(url: AppPaths.stocksCacheURL)
    ) {
        self.marketProvider = marketProvider
        self.newsProvider = newsProvider
        self.cache = cache
        if let cached = cache.loadOptional() {
            quotes = cached.quotes.filter(\.isRenderable)
            news = cached.news
            lastUpdated = cached.fetchedAt
            usingCachedData = true
        }
    }

    func refresh(symbols: [String]) async {
        let normalized = Self.normalizedSymbols(symbols)
        if let refreshTask {
            if activeSymbols != normalized {
                queuedSymbols = symbols
            }
            await refreshTask.value
            return
        }
        activeSymbols = normalized
        let task = Task { [weak self] in
            guard let self else { return }
            await self.runRefreshLoop(startingWith: symbols)
        }
        refreshTask = task
        await task.value
    }

    private func runRefreshLoop(startingWith symbols: [String]) async {
        var currentSymbols = symbols
        while true {
            activeSymbols = Self.normalizedSymbols(currentSymbols)
            await performRefresh(symbols: currentSymbols)
            guard let next = queuedSymbols else { break }
            queuedSymbols = nil
            currentSymbols = next
        }
        activeSymbols = []
        refreshTask = nil
    }

    private func performRefresh(symbols: [String]) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let normalized = Self.normalizedSymbols(symbols)
        guard !normalized.isEmpty else {
            quotes = []
            news = []
            usingCachedData = false
            lastUpdated = nil
            errorMessage = "Add at least one ticker symbol in Settings."
            return
        }

        AppLog.shared.info("Stocks refresh started for \(normalized.count) symbols")
        var quoteError: String?
        var newsError: String?
        var fetchedQuotes: [StockQuote] = []
        do {
            fetchedQuotes = try await marketProvider.quotes(for: normalized).filter(\.isRenderable)
        } catch {
            if !Self.isCancellation(error) {
                quoteError = error.localizedDescription
            }
        }

        var fetchedNews: [FinancialNewsItem] = []
        var didFetchNews = false
        if let first = normalized.first {
            do {
                fetchedNews = try await newsProvider.news(for: first)
                didFetchNews = true
            } catch {
                if !Self.isCancellation(error) {
                    newsError = error.localizedDescription
                }
            }
        }

        if !fetchedQuotes.isEmpty {
            let order = Dictionary(uniqueKeysWithValues: normalized.enumerated().map { ($0.element, $0.offset) })
            quotes = fetchedQuotes.sorted { (order[$0.symbol] ?? .max) < (order[$1.symbol] ?? .max) }
            usingCachedData = false
            lastUpdated = Date()
        } else if !quotes.isEmpty {
            usingCachedData = true
        }
        if didFetchNews {
            news = fetchedNews
        }
        if !fetchedQuotes.isEmpty || didFetchNews {
            let fetchedAt = lastUpdated ?? Date()
            cache.save(StockSnapshot(quotes: quotes, news: news, fetchedAt: fetchedAt))
        }
        var messages: [String] = []
        if let quoteError { messages.append(quoteError) }
        if let newsError { messages.append("News: \(newsError)") }
        errorMessage = messages.isEmpty ? nil : messages.joined(separator: "  ")
        AppLog.shared.info("Stocks refresh finished quotes=\(quotes.count) news=\(news.count) cached=\(usingCachedData) error=\(errorMessage ?? "none")")
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    private static func normalizedSymbols(_ symbols: [String]) -> [String] {
        var seen = Set<String>()
        return symbols
            .map { $0.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

private final class RSSParser: NSObject, XMLParserDelegate {
    private struct Item {
        var title = ""
        var link = ""
        var description = ""
        var pubDate = ""
        var source = "Yahoo Finance"
    }

    private var items: [Item] = []
    private var current: Item?
    private var currentElement = ""
    private var buffer = ""
    private var parseError: Error?

    func parse(data: Data) throws -> [FinancialNewsItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw parser.parserError ?? NetworkError.decoding("Invalid RSS feed")
        }
        if let parseError { throw parseError }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return items.prefix(25).enumerated().compactMap { index, item in
            guard !item.title.isEmpty, let url = URL(string: item.link) else { return nil }
            return FinancialNewsItem(
                id: "\(item.link)#\(index)",
                title: item.title.trimmingCharacters(in: .whitespacesAndNewlines),
                link: url,
                source: item.source.isEmpty ? "Yahoo Finance" : item.source,
                publishedAt: dateFormatter.date(from: item.pubDate),
                summary: Self.stripHTML(item.description)
            )
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName.lowercased()
        buffer = ""
        if currentElement == "item" { current = Item() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let element = elementName.lowercased()
        guard current != nil else { return }
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element {
        case "title": current?.title = value
        case "link": current?.link = value
        case "description": current?.description = value
        case "pubdate": current?.pubDate = value
        case "source": current?.source = value
        case "item":
            if let current { items.append(current) }
            current = nil
        default: break
        }
        buffer = ""
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }

    private static func stripHTML(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
