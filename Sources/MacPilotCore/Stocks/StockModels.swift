import Foundation

struct StockQuote: Codable, Identifiable, Equatable {
    var symbol: String
    var displayName: String
    var price: Double
    var previousClose: Double
    var currency: String
    var updatedAt: Date
    var isIndex: Bool

    var id: String { symbol }
    var change: Double { price - previousClose }
    var changePercent: Double {
        guard previousClose.isFinite, previousClose > 0, change.isFinite else { return 0 }
        return change / previousClose * 100
    }
    var isRenderable: Bool {
        price.isFinite && previousClose.isFinite && price > 0 && previousClose > 0
    }
}

struct FinancialNewsItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var link: URL
    var source: String
    var publishedAt: Date?
    var summary: String
}

struct StockSnapshot: Codable, Equatable {
    var quotes: [StockQuote]
    var news: [FinancialNewsItem]
    var fetchedAt: Date
}

enum StockSymbolName {
    static func displayName(for symbol: String) -> String {
        switch symbol.uppercased() {
        case "^SPX", "^GSPC": return "S&P 500"
        case "^DJI": return "Dow Jones"
        case "^IXIC", "^NDQ": return "Nasdaq"
        case "^RUT": return "Russell 2000"
        case "AAPL": return "Apple"
        case "MSFT": return "Microsoft"
        case "NVDA": return "NVIDIA"
        case "GOOGL": return "Alphabet"
        case "AMZN": return "Amazon"
        case "META": return "Meta"
        case "TSLA": return "Tesla"
        default: return symbol.uppercased()
        }
    }

    static func stooqSymbol(_ symbol: String) -> String {
        let value = symbol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("^") { return value }
        return value.contains(".") ? value : value + ".us"
    }

    static func yahooSymbol(_ symbol: String) -> String {
        switch symbol.uppercased() {
        case "^SPX": return "^GSPC"
        case "^NDQ": return "^IXIC"
        default: return symbol.uppercased()
        }
    }

    static func isIndex(_ symbol: String) -> Bool {
        symbol.hasPrefix("^")
    }
}

enum StockParseError: LocalizedError {
    case emptyCSV
    case noQuote(String)
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .emptyCSV: return "The market provider returned no data."
        case .noQuote(let symbol): return "No quote is available for \(symbol)."
        case .malformed(let detail): return "Market data parsing failed: \(detail)"
        }
    }
}

enum StooqCSV {
    static func latestQuote(from csv: String, requestedSymbol: String, now: Date = Date()) throws -> StockQuote {
        let lines = csv.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { throw StockParseError.emptyCSV }
        let headers = lines[0].split(separator: ",").map { String($0).lowercased() }
        guard let closeIndex = headers.firstIndex(of: "close") else {
            throw StockParseError.malformed("Missing close column")
        }
        let values = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard values.indices.contains(closeIndex) else { throw StockParseError.malformed("Missing close value") }
        let closeText = values[closeIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        guard closeText.lowercased() != "n/d", let close = Double(closeText) else {
            throw StockParseError.noQuote(requestedSymbol)
        }
        return StockQuote(
            symbol: requestedSymbol.uppercased(),
            displayName: StockSymbolName.displayName(for: requestedSymbol),
            price: close,
            previousClose: close,
            currency: "USD",
            updatedAt: now,
            isIndex: StockSymbolName.isIndex(requestedSymbol)
        )
    }

    static func previousClose(from csv: String, before dateText: String? = nil) throws -> Double? {
        let lines = csv.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return nil }
        let headers = lines[0].split(separator: ",").map { String($0).lowercased() }
        guard let closeIndex = headers.firstIndex(of: "close") else {
            throw StockParseError.malformed("Missing close column")
        }
        if let dateText,
           let dateIndex = headers.firstIndex(of: "date"),
           let matching = lines.dropFirst().first(where: { line in
               let fields = line.split(separator: ",", omittingEmptySubsequences: false)
               return fields.indices.contains(dateIndex) && fields[dateIndex] != dateText
           }) {
            let fields = matching.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.indices.contains(closeIndex) else { return nil }
            return Double(fields[closeIndex])
        }
        guard lines.count >= 3 else { return nil }
        let previous = lines[lines.count - 2].split(separator: ",", omittingEmptySubsequences: false)
        guard previous.indices.contains(closeIndex) else { return nil }
        return Double(previous[closeIndex])
    }

    static func timestamp(from csv: String) -> (date: String?, time: String?) {
        let lines = csv.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return (nil, nil) }
        let headers = lines[0].split(separator: ",").map { String($0).lowercased() }
        let values = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let dateIndex = headers.firstIndex(of: "date")
        let timeIndex = headers.firstIndex(of: "time")
        let date = dateIndex.flatMap { values.indices.contains($0) ? values[$0] : nil }
        let time = timeIndex.flatMap { values.indices.contains($0) ? values[$0] : nil }
        return (date, time)
    }
}
