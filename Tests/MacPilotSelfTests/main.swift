import AppKit
import Foundation
import Dispatch
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import MacPilotCore

private struct TestRunner {
    private(set) var passed = 0
    private(set) var failed = 0
    private(set) var skipped = 0

    mutating func run(_ name: String, _ body: () throws -> Void) {
        do {
            try body()
            passed += 1
            print("PASS  \(name)")
        } catch is TestSkip {
            skipped += 1
            print("SKIP  \(name): local listener bind is blocked by the test sandbox")
        } catch {
            failed += 1
            print("FAIL  \(name): \(error.localizedDescription)")
        }
    }
}

private struct TestSkip: Error {}

private enum TestFailure: LocalizedError {
    case assertion(String)
    var errorDescription: String? {
        switch self { case .assertion(let message): return message }
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw TestFailure.assertion(message) }
}

private func requireEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ message: String) throws {
    guard lhs == rhs else { throw TestFailure.assertion("\(message): \(lhs) != \(rhs)") }
}

private func requirePermissions(_ expected: Int, at url: URL, _ message: String) throws {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
    try requireEqual(permissions, expected, message)
}

private final class AsyncTestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<Void, Error>?

    var result: Result<Void, Error>? {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    func store(_ result: Result<Void, Error>) {
        lock.lock(); stored = result; lock.unlock()
    }
}

private func runMainActorTest(timeout: TimeInterval = 8, _ body: @escaping @MainActor () async throws -> Void) throws {
    let box = AsyncTestBox()
    Task { @MainActor in
        do {
            try await body()
            box.store(.success(()))
        } catch {
            box.store(.failure(error))
        }
    }
    let deadline = Date().addingTimeInterval(timeout)
    while box.result == nil && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    guard let result = box.result else {
        throw TestFailure.assertion("timed out waiting for main-actor test")
    }
    try result.get()
}

private func writeTestPNG(to url: URL, red: CGFloat) throws {
    let width = 36
    let height = 48
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw TestFailure.assertion("could not create test bitmap context")
    }
    context.setFillColor(CGColor(red: red, green: 0.48, blue: 0.85, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw TestFailure.assertion("could not create test image")
    }
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw TestFailure.assertion("could not create PNG destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw TestFailure.assertion("could not write test PNG")
    }
}

private final class StubMarketProvider: MarketDataProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let response: Result<[StockQuote], Error>
    private let delay: Duration?
    private var calls = 0
    private(set) var observedCancellation = false

    init(response: Result<[StockQuote], Error>, delay: Duration? = nil) {
        self.response = response
        self.delay = delay
    }

    var callCount: Int {
        lock.lock(); defer { lock.unlock() }
        return calls
    }

    func quotes(for symbols: [String]) async throws -> [StockQuote] {
        lock.lock(); calls += 1; lock.unlock()
        if let delay { try await Task.sleep(for: delay) }
        if Task.isCancelled {
            lock.lock(); observedCancellation = true; lock.unlock()
            throw URLError(.cancelled)
        }
        return try response.get()
    }
}

private final class StubNewsProvider: FinancialNewsProviding, @unchecked Sendable {
    private let response: Result<[FinancialNewsItem], Error>

    init(response: Result<[FinancialNewsItem], Error>) {
        self.response = response
    }

    func news(for symbol: String) async throws -> [FinancialNewsItem] {
        try response.get()
    }
}

private func testQuote(price: Double = 100, previousClose: Double = 90) -> StockQuote {
    StockQuote(
        symbol: "AAPL",
        displayName: "Apple",
        price: price,
        previousClose: previousClose,
        currency: "USD",
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
        isIndex: false
    )
}

private func weatherSnapshot(
    currentTemperature: Double = 18,
    hourly: [HourlyWeather] = [],
    daily: [DailyWeather] = []
) -> WeatherSnapshot {
    WeatherSnapshot(
        fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
        locationName: "Test Location",
        latitude: 37,
        longitude: -122,
        timeZoneIdentifier: "America/Los_Angeles",
        current: CurrentWeather(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            temperatureCelsius: currentTemperature,
            apparentTemperatureCelsius: 18,
            humidity: 50,
            precipitationMillimeters: 0,
            windSpeedKPH: 8,
            isDay: true,
            weatherCode: 0
        ),
        hourly: hourly,
        daily: daily
    )
}

private var runner = TestRunner()

private final class AgentTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var approvedValue = false
    private var approvalCountValue = 0

    var approved: Bool {
        get { lock.lock(); defer { lock.unlock() }; return approvedValue }
        set { lock.lock(); approvedValue = newValue; lock.unlock() }
    }

    var approvalCount: Int {
        lock.lock(); defer { lock.unlock() }; return approvalCountValue
    }

    func approve(_ request: AgentApprovalRequest) async -> Bool {
        lock.lock()
        approvalCountValue += 1
        let value = approvedValue
        lock.unlock()
        return value
    }
}

private final class AgentReadyState: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var portValue: UInt16?
    private var errorValue: String?
    let semaphore = DispatchSemaphore(value: 0)

    func ready(port: UInt16) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        portValue = port
        semaphore.signal()
    }

    func failed(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        errorValue = message
        semaphore.signal()
    }

    func outcome() -> Result<UInt16, Error> {
        if let portValue { return .success(portValue) }
        return .failure(TestFailure.assertion("Local agent server failed: \(errorValue ?? "timeout")"))
    }
}

private func agentHTTPRequest(
    port: UInt16,
    path: String,
    method: String = "GET",
    token: String? = nil,
    body: Data? = nil
) async throws -> (Int, Data) {
    guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else {
        throw TestFailure.assertion("invalid local agent URL")
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.timeoutInterval = 8
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let body {
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else {
        throw TestFailure.assertion("local agent returned a non-HTTP response")
    }
    return (http.statusCode, data)
}

private func runAgentServerIntegrationTest() throws {
    let semaphore = DispatchSemaphore(value: 0)
    var outcome: Result<Void, Error>?
    Task {
        do {
            try await performAgentServerIntegrationTest()
            outcome = .success(())
        } catch {
            outcome = .failure(error)
        }
        semaphore.signal()
    }
    semaphore.wait()
    try outcome?.get()
}

private func performAgentServerIntegrationTest() async throws {
    let token = "macpilot-test-token-0123456789abcdef0123456789abcdef"
    let state = AgentTestState()
    let ready = AgentReadyState()
    let server = LocalAgentServer(
        token: token,
        requestedPort: 0,
        approvalHandler: { request in await state.approve(request) },
        activityHandler: { _ in },
        activityProvider: { [] },
        searchProvider: { .duckDuckGo },
        readyHandler: { port in ready.ready(port: port) },
        errorHandler: { message in ready.failed(message) }
    )
    server.start()
    defer { server.stop() }
    guard ready.semaphore.wait(timeout: .now() + 6) == .success else {
        throw TestFailure.assertion("Timed out starting local agent server")
    }
    let port: UInt16
    switch ready.outcome() {
    case .success(let value):
        port = value
    case .failure(let error):
        if error.localizedDescription.contains("Operation not permitted") {
            throw TestSkip()
        }
        throw error
    }

    let (healthStatus, healthData) = try await agentHTTPRequest(port: port, path: "/health")
    try requireEqual(healthStatus, 200, "health status")
    let health = try JSONDecoder().decode(AgentHealthResponse.self, from: healthData)
    try requireEqual(health.status, "ok", "health state")
    try requireEqual(health.tools, AgentToolCatalog.all.count, "tool count")

    let (unauthorizedStatus, _) = try await agentHTTPRequest(port: port, path: "/v1/tools")
    try requireEqual(unauthorizedStatus, 401, "tool catalog must require bearer auth")

    let (toolsStatus, toolsData) = try await agentHTTPRequest(port: port, path: "/v1/tools", token: token)
    try requireEqual(toolsStatus, 200, "authorized tool catalog status")
    let tools = try JSONDecoder().decode([AgentToolDescriptor].self, from: toolsData)
    try requireEqual(tools.count, AgentToolCatalog.all.count, "authorized tool count")

    let listBody = try JSONEncoder().encode(AgentExecutionRequest(
        tool: .listApplications,
        arguments: .object([:]),
        callID: "test-list-apps"
    ))
    let (listStatus, listData) = try await agentHTTPRequest(
        port: port,
        path: "/v1/tools/execute",
        method: "POST",
        token: token,
        body: listBody
    )
    try requireEqual(listStatus, 200, "list applications status")
    let listResponse = try JSONDecoder().decode(AgentExecutionResponse.self, from: listData)
    try require(listResponse.success, "list applications should succeed")
    try require(listResponse.output.contains(".app"), "list applications should include app bundles")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MacPilotAgentTest-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("approval-test.txt")
    let writeBody = try JSONEncoder().encode(AgentExecutionRequest(
        tool: .writeFile,
        arguments: .object([
            "path": .string(file.path),
            "content": .string("MacPilot local agent approved write.")
        ]),
        callID: "test-write-denied"
    ))

    state.approved = false
    let (deniedStatus, deniedData) = try await agentHTTPRequest(
        port: port,
        path: "/v1/tools/execute",
        method: "POST",
        token: token,
        body: writeBody
    )
    try requireEqual(deniedStatus, 200, "denied write status")
    let deniedResponse = try JSONDecoder().decode(AgentExecutionResponse.self, from: deniedData)
    try require(!deniedResponse.success, "denied write must fail")
    try require(!FileManager.default.fileExists(atPath: file.path), "denied write must not create a file")
    try requireEqual(state.approvalCount, 1, "approval handler should be called once")

    state.approved = true
    let approvedBody = try JSONEncoder().encode(AgentExecutionRequest(
        tool: .writeFile,
        arguments: .object([
            "path": .string(file.path),
            "content": .string("MacPilot local agent approved write.")
        ]),
        callID: "test-write-approved"
    ))
    let (approvedStatus, approvedData) = try await agentHTTPRequest(
        port: port,
        path: "/v1/tools/execute",
        method: "POST",
        token: token,
        body: approvedBody
    )
    try requireEqual(approvedStatus, 200, "approved write status")
    let approvedResponse = try JSONDecoder().decode(AgentExecutionResponse.self, from: approvedData)
    try require(approvedResponse.success, "approved write should succeed: \(approvedResponse.output)")
    let saved = try String(contentsOf: file, encoding: .utf8)
    try requireEqual(saved, "MacPilot local agent approved write.", "written content")
    try requireEqual(state.approvalCount, 2, "approval handler should be called twice")
}

runner.run("Weather duplicate forecast keys are filtered") {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let snapshot = weatherSnapshot(
        hourly: [
            HourlyWeather(date: date, temperatureCelsius: 10, precipitationProbability: 0, weatherCode: 0),
            HourlyWeather(date: date, temperatureCelsius: 11, precipitationProbability: 0, weatherCode: 0),
            HourlyWeather(date: date.addingTimeInterval(3_600), temperatureCelsius: 12, precipitationProbability: 0, weatherCode: 3)
        ],
        daily: [
            DailyWeather(date: date, highCelsius: 14, lowCelsius: 8, precipitationProbability: 0, weatherCode: 0, sunrise: nil, sunset: nil),
            DailyWeather(date: date, highCelsius: 15, lowCelsius: 9, precipitationProbability: 0, weatherCode: 0, sunrise: nil, sunset: nil)
        ]
    )
    try requireEqual(snapshot.renderableHourly.count, 2, "hourly count")
    try requireEqual(snapshot.renderableDaily.count, 1, "daily count")
    try require(snapshot.hasRenderableData, "expected renderable weather")
}

runner.run("Weather rejects non-finite measurements") {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let snapshot = weatherSnapshot(
        currentTemperature: .nan,
        hourly: [HourlyWeather(date: date, temperatureCelsius: .infinity, precipitationProbability: 0, weatherCode: 0)],
        daily: [DailyWeather(date: date, highCelsius: .nan, lowCelsius: 2, precipitationProbability: 0, weatherCode: 0, sunrise: nil, sunset: nil)]
    )
    try require(!snapshot.hasRenderableData, "non-finite weather must not be renderable")
    try require(snapshot.renderableHourly.isEmpty, "hourly must be empty")
    try require(snapshot.renderableDaily.isEmpty, "daily must be empty")
}

runner.run("Calculator respects precedence") {
    var evaluator = try ExpressionEvaluator(expression: "2 + 3 * 4", angleMode: .degrees)
    let value = try evaluator.evaluate()
    try require(abs(value - 14) < 0.000_001, "expected 14")
}

runner.run("Calculator evaluates scientific functions") {
    var evaluator = try ExpressionEvaluator(expression: "sqrt(81) + sin(30)", angleMode: .degrees)
    let value = try evaluator.evaluate()
    try require(abs(value - 9.5) < 0.000_001, "expected 9.5")
}

runner.run("Calculator reports division by zero") {
    var evaluator = try ExpressionEvaluator(expression: "1 / 0", angleMode: .degrees)
    do {
        _ = try evaluator.evaluate()
        throw TestFailure.assertion("division by zero did not throw")
    } catch is CalculatorError {
        return
    }
}

runner.run("Stooq CSV parser rejects unavailable quotes") {
    do {
        _ = try StooqCSV.latestQuote(
            from: "Symbol,Date,Time,Open,High,Low,Close,Volume\nAAPL.US,N/D,N/D,N/D,N/D,N/D,N/D,N/D",
            requestedSymbol: "AAPL"
        )
        throw TestFailure.assertion("N/D quote should not parse")
    } catch is StockParseError {
        return
    }
}

runner.run("Yahoo chart parser produces finite quote") {
    let json = """
    {"chart":{"result":[{"meta":{"symbol":"AAPL","shortName":"Apple Inc.","currency":"USD","regularMarketPrice":195.12,"chartPreviousClose":193.75,"regularMarketTime":1700000000},"indicators":{"quote":[{"close":[193.0,193.75,195.12]}]}}],"error":null}}
    """
    let quote = try YahooChartParser.quote(from: Data(json.utf8), requestedSymbol: "AAPL")
    try requireEqual(quote.symbol, "AAPL", "symbol")
    try require(abs(quote.price - 195.12) < 0.000_001, "price")
    try require(abs(quote.previousClose - 193.75) < 0.000_001, "previous close")
    try require(quote.isRenderable, "quote should be renderable")
}

runner.run("Yahoo chart parser prefers the immediate previous close") {
    let json = """
    {"chart":{"result":[{"meta":{"symbol":"AAPL","shortName":"Apple Inc.","currency":"USD","regularMarketPrice":100,"previousClose":98.5,"chartPreviousClose":80,"regularMarketTime":1700172800},"indicators":{"quote":[{"close":[80,90,100]}]}}],"error":null}}
    """
    let quote = try YahooChartParser.quote(from: Data(json.utf8), requestedSymbol: "AAPL")
    try require(abs(quote.previousClose - 98.5) < 0.000_001, "meta.previousClose should win")
    try require(abs(quote.changePercent - 1.5228426396) < 0.000_1, "daily percent must use immediate prior close")
}

runner.run("Yahoo chart parser derives prior close from the latest completed bar") {
    let json = """
    {"chart":{"result":[{"meta":{"symbol":"AAPL","shortName":"Apple Inc.","currency":"USD","regularMarketPrice":100,"chartPreviousClose":80,"regularMarketTime":1700172800,"gmtoffset":-18000},"timestamp":[1700000000,1700086400,1700172800],"indicators":{"quote":[{"close":[80,90,100]}]}}],"error":null}}
    """
    let quote = try YahooChartParser.quote(from: Data(json.utf8), requestedSymbol: "AAPL")
    try require(abs(quote.previousClose - 90) < 0.000_001, "previous trading day close should be used instead of chartPreviousClose")
    try require(abs(quote.changePercent - 11.1111111111) < 0.000_1, "percent should compare against prior day")
}

runner.run("Yahoo chart parser treats last daily close as previous close before a new bar") {
    let json = """
    {"chart":{"result":[{"meta":{"symbol":"AAPL","shortName":"Apple Inc.","currency":"USD","regularMarketPrice":100,"chartPreviousClose":80,"regularMarketTime":1700270000},"indicators":{"quote":[{"close":[80,90,91]}]}}],"error":null}}
    """
    let quote = try YahooChartParser.quote(from: Data(json.utf8), requestedSymbol: "AAPL")
    try require(abs(quote.previousClose - 91) < 0.000_001, "last completed daily close should be previous close")
}

runner.run("Concurrent stock refreshes share one in-flight request and are not cancelled") {
    try runMainActorTest {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotStocks-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let market = StubMarketProvider(
            response: .success([testQuote(price: 101, previousClose: 98)]),
            delay: .milliseconds(120)
        )
        let news = StubNewsProvider(response: .success([]))
        let service = StocksService(
            marketProvider: market,
            newsProvider: news,
            cache: JSONFileStore(url: url)
        )
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await service.refresh(symbols: ["aapl"]) }
            group.addTask { await service.refresh(symbols: ["AAPL"]) }
            await group.waitForAll()
        }
        try requireEqual(market.callCount, 1, "identical concurrent refreshes should be deduplicated")
        try require(!market.observedCancellation, "in-flight request must not be cancelled")
        try requireEqual(service.quotes.first?.price, 101, "fresh quote should be published")
        try require(!service.usingCachedData, "fresh quotes must not be marked cached")
    }
}

runner.run("News failures do not mark fresh quotes stale and preserve cached headlines") {
    try runMainActorTest {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotStocks-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = JSONFileStore<StockSnapshot>(url: url)
        let oldNews = FinancialNewsItem(
            id: "old",
            title: "Cached headline",
            link: URL(string: "https://example.com/news")!,
            source: "Test",
            publishedAt: Date(timeIntervalSince1970: 1_699_000_000),
            summary: ""
        )
        let saved = store.save(StockSnapshot(
            quotes: [testQuote(price: 99, previousClose: 97)],
            news: [oldNews],
            fetchedAt: Date().addingTimeInterval(-3_600)
        ))
        try require(saved, "test cache should save")
        let market = StubMarketProvider(response: .success([testQuote(price: 102, previousClose: 99)]))
        let news = StubNewsProvider(response: .failure(URLError(.timedOut)))
        let service = StocksService(marketProvider: market, newsProvider: news, cache: store)
        try require(service.usingCachedData, "service should load the cached snapshot first")
        await service.refresh(symbols: ["AAPL"])
        try requireEqual(service.quotes.first?.price, 102, "fresh quote should replace cache")
        try require(!service.usingCachedData, "news failure must not mark fresh quotes cached")
        try requireEqual(service.news.first?.title, "Cached headline", "headlines should be preserved on failure")
        try require(service.errorMessage?.contains("News:") == true, "news error should remain visible")
    }
}

runner.run("Cancelled stock requests do not surface as market errors") {
    try runMainActorTest {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotStocks-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let market = StubMarketProvider(response: .failure(URLError(.cancelled)))
        let news = StubNewsProvider(response: .failure(URLError(.cancelled)))
        let service = StocksService(
            marketProvider: market,
            newsProvider: news,
            cache: JSONFileStore(url: url)
        )
        await service.refresh(symbols: ["AAPL"])
        try require(service.errorMessage == nil, "cancellation should be silent")
    }
}

runner.run("Browser media probe parses Media Session metadata and YouTube artwork") {
    let output = [
        "1", "3",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "Video Title - YouTube",
        "Channel Name",
        "Album Name",
        "https://example.com/artwork.jpg",
        "42.5", "240", "1"
    ].joined(separator: "\u{1F}")
    let playback = MediaProbeParser.parse(
        output: output,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try require(playback != nil, "probe should parse")
    guard let playback else { return }
    try requireEqual(playback.title, "Video Title", "cleaned video title")
    try requireEqual(playback.artist, "Channel Name", "channel name")
    try requireEqual(playback.source, .youtubeChrome, "source")
    try requireEqual(playback.artworkURL?.absoluteString, "https://example.com/artwork.jpg", "artwork")
    try requireEqual(playback.position, 42.5, "position")
    try requireEqual(playback.duration, 240, "duration")
    try require(playback.isPlaying, "playing state")
    try require(playback.canPlayPause && playback.canSkip, "transport controls")
    try requireEqual(playback.browserTarget?.tabIndex, 3, "browser tab target")
    try require(playback.canAdjustSpeed, "YouTube browser probe supports speed control")

    let speedOutput = [
        "1", "3", "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "Video Title - YouTube", "Channel Name", "", "https://example.com/artwork.jpg",
        "42.5", "240", "1", "video", "1.5"
    ].joined(separator: "\u{1F}")
    let speedPlayback = MediaProbeParser.parse(
        output: speedOutput,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try requireEqual(speedPlayback?.contentKind, .video, "video contentKind")
    try requireEqual(speedPlayback?.playbackRate, 1.5, "parsed playbackRate")
    try requireEqual(speedPlayback?.canAdjustSpeed, true, "speed control enabled for YouTube video")
    try requireEqual(MediaPlayback.formatSpeed(0.5), "0.5x", "0.5x format")
    try requireEqual(MediaPlayback.formatSpeed(1.0), "1x", "1x format")
    try requireEqual(MediaPlayback.formatSpeed(1.25), "1.25x", "1.25x format")
    try requireEqual(MediaPlayback.formatSpeed(1.5), "1.5x", "1.5x format")
    try requireEqual(MediaPlayback.formatSpeed(2.0), "2x", "2x format")
}

runner.run("VideoActivityManager detects streaming platforms, handles multi-tab & simultaneous music/video") {
    try runMainActorTest {
        let ytRow = [
            "1", "2", "https://www.youtube.com/watch?v=yt999",
            "SwiftUI Animations - YouTube", "Apple Developer", "", "https://i.ytimg.com/vi/yt999/hqdefault.jpg",
            "30", "180", "1", "video", "1.25", "1", "0", "1"
        ].joined(separator: "\u{1F}")
        let netflixRow = [
            "1", "4", "https://www.netflix.com/watch/81000",
            "Severance S2E1 | Netflix", "Netflix", "", "",
            "120", "3000", "0", "video", "1", "0", "0", "0"
        ].joined(separator: "\u{1F}")
        let multi = MediaProbeParser.parseAll(
            output: ytRow + "\u{1E}" + netflixRow,
            applicationName: "Google Chrome",
            bundleIdentifier: "com.google.Chrome"
        )
        try requireEqual(multi.count, 2, "multi-tab probe returns both browser video tabs")
        try requireEqual(multi[0].isMuted, true, "YouTube muted state parsed")
        try requireEqual(multi[0].isActiveBrowserTab, true, "YouTube active tab flag parsed")
        try requireEqual(multi[1].source, .netflix, "Netflix source detected")
        try requireEqual(VideoPlatform.detect(from: multi[1]), .netflix, "Netflix platform detected")

        let primeTab = MediaProbeParser.parseTab(
            url: URL(string: "https://www.primevideo.com/detail/0123")!,
            tabTitle: "Fallout - Prime Video",
            windowIndex: 1,
            tabIndex: 1,
            isPlaying: true,
            applicationName: "Safari",
            bundleIdentifier: "com.apple.Safari"
        )
        try requireEqual(primeTab?.source, .primeVideo, "Prime Video detected")
        try requireEqual(primeTab?.sourceLabel, "Prime Video · Safari", "Prime Video Safari label")

        let spotifyMusic = MediaPlayback(
            title: "Midnight City",
            artist: "M83",
            album: nil,
            source: .spotify,
            artworkURL: nil,
            sourceURL: nil,
            position: 45,
            duration: 243,
            isPlaying: true,
            canPlayPause: true,
            canSkip: true,
            canSeek: true,
            updatedAt: Date(),
            sourceApplicationName: "Spotify",
            sourceBundleIdentifier: "com.spotify.client",
            contentKind: .audio
        )

        let manager = VideoActivityManager()
        manager.ingest(candidates: multi + [spotifyMusic], fallbackNowPlaying: spotifyMusic)
        try requireEqual(manager.videoSessions.count, 2, "deduplicated video sessions")
        try require(manager.hasBothMusicAndVideo, "simultaneous music and video detected")
        try requireEqual(manager.primaryVideo?.platform, .youtube, "playing YouTube prioritized over paused Netflix")
        try requireEqual(manager.primaryMusic?.source, .spotify, "music tracked separately")

        // Switch between video tabs and between music/video
        manager.selectVideo(id: manager.videoSessions[1].id)
        try requireEqual(manager.primaryVideo?.platform, .netflix, "switching browser video tab updates primaryVideo")
        manager.switchToMusic()
        try require(!manager.isVideoPrioritized, "user can switch focus to music")
        try requireEqual(manager.effectivePlayback?.source, .spotify, "music becomes effective playback")
        manager.switchToVideo()
        try require(manager.isVideoPrioritized, "user can switch focus back to video")

        // Closing all video tabs clears video and falls back cleanly to music
        manager.ingest(candidates: [spotifyMusic], fallbackNowPlaying: spotifyMusic)
        try require(manager.primaryVideo == nil, "closing video tabs clears primaryVideo")
        try require(!manager.isVideoPrioritized, "reverts to music when video closes")
        try requireEqual(manager.effectivePlayback?.source, .spotify, "effective playback stays Spotify")
    }
}

runner.run("Chrome tab-title fallback extracts YouTube Music title, artist, and thumbnail") {
    let url = URL(string: "https://music.youtube.com/watch?v=abc123XYZ")!
    let playback = MediaProbeParser.parseTab(
        url: url,
        tabTitle: "Song Title - Artist Name - YouTube Music",
        windowIndex: 1,
        tabIndex: 2,
        isPlaying: true,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try require(playback != nil, "tab fallback should parse")
    guard let playback else { return }
    try requireEqual(playback.title, "Song Title", "song title")
    try requireEqual(playback.artist, "Artist Name", "artist")
    try requireEqual(playback.source, .youtubeMusicChrome, "YouTube Music source")
    try requireEqual(playback.artworkURL?.absoluteString, "https://i.ytimg.com/vi/abc123XYZ/hqdefault.jpg", "video thumbnail")
    try require(playback.isPlaying, "CoreAudio active audio state")
    try require(!playback.canPlayPause, "tab fallback must not claim playback controls")
}

runner.run("Chrome tab-title fallback handles regular YouTube videos") {
    let url = URL(string: "https://www.youtube.com/watch?v=video123")!
    let playback = MediaProbeParser.parseTab(
        url: url,
        tabTitle: "Useful Video - YouTube",
        windowIndex: 2,
        tabIndex: 1,
        isPlaying: false,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try require(playback != nil, "YouTube tab fallback should parse")
    guard let playback else { return }
    try requireEqual(playback.title, "Useful Video", "video title")
    try requireEqual(playback.artist, "YouTube", "artist fallback")
    try requireEqual(playback.source, .youtubeChrome, "YouTube source")
    try requireEqual(playback.artworkURL?.absoluteString, "https://i.ytimg.com/vi/video123/hqdefault.jpg", "thumbnail")
    try require(!playback.isPlaying, "paused state")
}

runner.run("Chromium metadata labels non-Chrome applications accurately") {
    let output = [
        "1", "1", "https://www.youtube.com/watch?v=brave123",
        "Brave Video - YouTube", "Creator", "", "", "0", "0", "1"
    ].joined(separator: "\u{1F}")
    let playback = MediaProbeParser.parse(
        output: output,
        applicationName: "Brave Browser",
        bundleIdentifier: "com.brave.Browser"
    )
    try requireEqual(playback?.sourceLabel, "YouTube · Brave Browser", "source label")
}

runner.run("Accessibility media reader parses spoken progress descriptions") {
    let spoken = AccessibilityMediaReader.parseProgressText("1 Minutes 11 Seconds of 5 Minutes 4 Seconds")
    try requireEqual(spoken?.position, 71, "spoken position")
    try requireEqual(spoken?.duration, 304, "spoken duration")

    let colon = AccessibilityMediaReader.parseProgressText("0:42 of 3:15")
    try requireEqual(colon?.position, 42, "colon position")
    try requireEqual(colon?.duration, 195, "colon duration")

    let partial = AccessibilityMediaReader.parseProgressText("12 seconds of 10 minutes")
    try requireEqual(partial?.position, 12, "partial position")
    try requireEqual(partial?.duration, 600, "partial duration")

    let hours = AccessibilityMediaReader.parseProgressText("1:02:03 of 2:00:00")
    try requireEqual(hours?.position, 3723, "hours position")
    try requireEqual(hours?.duration, 7200, "hours duration")

    try require(AccessibilityMediaReader.parseProgressText("no progress") == nil, "invalid text must not parse")
}

runner.run("PWA classifier distinguishes YouTube Music, YouTube, and other PWAs") {
    try requireEqual(PWAClassifier.kind(shortcutURL: "https://music.youtube.com/?source=pwa"), .youtubeMusic, "YouTube Music PWA")
    try requireEqual(PWAClassifier.kind(shortcutURL: "https://www.youtube.com/?feature=ytca"), .youtube, "YouTube PWA")
    try requireEqual(PWAClassifier.kind(shortcutURL: "https://example.com/dashboard"), .generic, "generic PWA")
    try requireEqual(PWAClassifier.kind(shortcutURL: "not a url"), .generic, "invalid URL")
}

runner.run("PWA source labels do not duplicate the media app name") {
    let ytMusic = MediaPlayback(
        title: "Track", artist: "Artist", album: nil, source: .youtubeMusicChrome,
        artworkURL: nil, sourceURL: nil, position: nil, duration: nil, isPlaying: true,
        canPlayPause: true, canSkip: true, canSeek: false, updatedAt: Date(),
        sourceApplicationName: "YouTube Music", sourceBundleIdentifier: "com.google.Chrome.app.music"
    )
    try requireEqual(ytMusic.sourceLabel, "YouTube Music", "YouTube Music label")
    let yt = MediaPlayback(
        title: "Video", artist: "Channel", album: nil, source: .youtubeChrome,
        artworkURL: nil, sourceURL: nil, position: nil, duration: nil, isPlaying: true,
        canPlayPause: true, canSkip: true, canSeek: false, updatedAt: Date(),
        sourceApplicationName: "YouTube", sourceBundleIdentifier: "com.google.Chrome.app.youtube"
    )
    try requireEqual(yt.sourceLabel, "YouTube", "YouTube label")
}

runner.run("SQLite migration creates every required table") {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacPilotSelfTests-\(UUID().uuidString).sqlite3")
    defer { try? FileManager.default.removeItem(at: url) }
    let database = try SQLiteDatabase(url: url)
    let rows = try database.rows("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")
    let names = Set(rows.compactMap { $0.string("name") })
    for table in ["conversations", "messages", "notes", "tasks", "focus_sessions", "media_history"] {
        try require(names.contains(table), "missing table \(table)")
    }
    try requirePermissions(0o600, at: url, "SQLite database must be owner-only 0600")
    for suffix in ["-wal", "-shm"] {
        let sidecar = URL(fileURLWithPath: url.path + suffix)
        if FileManager.default.fileExists(atPath: sidecar.path) {
            try requirePermissions(0o600, at: sidecar, "SQLite sidecar \(suffix) must be owner-only 0600")
        }
    }
    let memoryDatabase = try SQLiteDatabase.inMemory()
    try requireEqual(memoryDatabase.path, ":memory:", "in-memory fallback must use a real in-memory database")
}

runner.run("Application library scans real installed app bundles") {
    let applications = LauncherStore.scanApplications()
    try require(applications.count >= 5, "expected installed applications")
    try requireEqual(Set(applications.map(\.path)).count, applications.count, "application paths must be unique")
    try require(applications.allSatisfy { $0.path.hasSuffix(".app") }, "all entries must be app bundles")
}

runner.run("Solar events use the selected location's timezone") {
    let zone = TimeZone(identifier: "America/Los_Angeles")!
    let noon = ISO8601DateFormatter().date(from: "2026-12-16T20:00:00Z")!
    let events = SolarCalculator.events(for: noon, latitude: 37.3230, longitude: -122.0322, timeZone: zone)
    guard let sunrise = events.sunrise, let sunset = events.sunset else {
        throw TestFailure.assertion("expected sunrise and sunset")
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    try requireEqual(calendar.component(.hour, from: sunrise), 7, "Cupertino sunrise should be in the 7 AM hour")
    try require((16...17).contains(calendar.component(.hour, from: sunset)), "Cupertino sunset should be in the 4–5 PM range")
    try require(sunrise < sunset, "sunrise must precede sunset")
    let daylight = events.daylightDuration ?? 0
    try require(daylight > 9 * 3_600 && daylight < 10 * 3_600, "expected about 9.5 hours of December daylight")
}

runner.run("Off-screen widget frames are clamped onto the visible screen") {
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let clamped = WidgetPanelController.clampedFrame(CGRect(x: 1322, y: 759, width: 360, height: 280), to: visible)
    try requireEqual(clamped.maxX, visible.maxX - 12, "right edge")
    try requireEqual(clamped.maxY, visible.maxY - 12, "top edge")
    try requireEqual(clamped.width, 360, "width")
    try requireEqual(clamped.height, 280, "height")
    let oversized = WidgetPanelController.clampedFrame(CGRect(x: -200, y: -200, width: 3000, height: 2000), to: visible)
    try require(oversized.minX >= 12 && oversized.maxX <= visible.maxX - 12, "oversized frame must fit horizontally")
    try require(oversized.minY >= 12 && oversized.maxY <= visible.maxY - 12, "oversized frame must fit vertically")
}

runner.run("Smart Wallpaper library persists metadata, rotation, and recovery") {
    try runMainActorTest {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotWallpaperTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storeURL = root.appendingPathComponent("wallpaper-library.json")
        let firstURL = root.appendingPathComponent("Sunrise.png")
        let secondURL = root.appendingPathComponent("Garden.png")
        let invalidURL = root.appendingPathComponent("notes.txt")
        try writeTestPNG(to: firstURL, red: 0.95)
        try writeTestPNG(to: secondURL, red: 0.2)
        try "not an image".write(to: invalidURL, atomically: true, encoding: .utf8)

        let store = WallpaperStore(storeURL: storeURL, autoStart: false)
        let added = store.addImages(from: [firstURL, secondURL, firstURL, invalidURL])
        try requireEqual(added, 2, "expected two unique supported photos")
        try requireEqual(store.images.count, 2, "stored photo count")
        let firstID = store.images[0].id
        let secondID = store.images[1].id
        try requireEqual(store.currentImage?.id, firstID, "first added photo becomes current")
        try require(store.loadImage(for: store.images[0]) != nil, "full image should decode with ImageIO/AppKit")
        try require(store.thumbnail(for: store.images[0]) != nil, "thumbnail should decode with ImageIO")

        store.next()
        try requireEqual(store.currentImage?.id, secondID, "sequential next photo")
        store.toggleFavorite(id: secondID)
        store.intervalSeconds = 120
        store.autoPlay = false
        store.isPaused = true
        store.order = .shuffle
        store.fitMode = .fit
        store.transition = .slide

        let reloaded = WallpaperStore(storeURL: storeURL, autoStart: false)
        try requireEqual(reloaded.images.map(\.id), [firstID, secondID], "photo order should persist")
        try requireEqual(reloaded.currentImage?.id, secondID, "current photo should persist")
        try requireEqual(reloaded.intervalSeconds, 120, "interval should persist")
        try requireEqual(reloaded.autoPlay, false, "autoPlay should persist")
        try requireEqual(reloaded.isPaused, true, "pause state should persist")
        try requireEqual(reloaded.order, .shuffle, "playback order should persist")
        try requireEqual(reloaded.fitMode, .fit, "fit mode should persist")
        try requireEqual(reloaded.transition, .slide, "transition should persist")
        try require(reloaded.images.first(where: { $0.id == secondID })?.isFavorite == true, "favorite should persist")

        reloaded.next()
        try requireEqual(reloaded.currentImage?.id, firstID, "shuffle avoids repeating the current photo")
        reloaded.order = .sequential
        reloaded.select(id: secondID)
        reloaded.next()
        try requireEqual(reloaded.currentImage?.id, firstID, "sequential next wraps")
        reloaded.previous()
        try requireEqual(reloaded.currentImage?.id, secondID, "previous moves backward")
        reloaded.move(id: firstID, direction: 1)
        try requireEqual(reloaded.images.map(\.id), [secondID, firstID], "reordering should persist")

        try FileManager.default.removeItem(at: secondURL)
        try require(reloaded.isMissing(reloaded.images[0]), "removed file should be reported missing")
        try requireEqual(reloaded.missingImageCount, 1, "missing file count")

        let replacementURL = root.appendingPathComponent("Garden-Restored.png")
        try writeTestPNG(to: replacementURL, red: 0.3)
        try require(reloaded.relocate(id: secondID, to: replacementURL), "relocate should update the reference")
        try require(!reloaded.isMissing(reloaded.images[0]), "relocated photo should resolve again")
        try requireEqual(reloaded.images[0].path, replacementURL.standardizedFileURL.path, "relocated path")

        try FileManager.default.removeItem(at: replacementURL)
        reloaded.removeMissing()
        try requireEqual(reloaded.images.map(\.id), [firstID], "remove missing keeps accessible photos")
        try requireEqual(reloaded.currentImage?.id, firstID, "current photo repairs after removal")

        reloaded.resetSettings()
        try requireEqual(reloaded.intervalSeconds, 300, "reset interval")
        try requireEqual(reloaded.autoPlay, true, "reset autoPlay")
        try requireEqual(reloaded.isPaused, false, "reset pause")
        try requireEqual(reloaded.order, .sequential, "reset order")
        try requireEqual(reloaded.fitMode, .fill, "reset fit")
        try requireEqual(reloaded.transition, .crossfade, "reset transition")
        try requireEqual(reloaded.images.count, 1, "reset settings must preserve photos")

        reloaded.removeAll()
        try require(reloaded.images.isEmpty && reloaded.currentImage == nil, "remove all clears references")

        let legacyURL = root.appendingPathComponent("legacy-library.json")
        try Data("{}".utf8).write(to: legacyURL)
        let legacy = WallpaperStore(storeURL: legacyURL, autoStart: false)
        try require(legacy.images.isEmpty, "legacy document defaults to empty library")
        try requireEqual(legacy.intervalSeconds, 300, "legacy default interval")
        try requireEqual(legacy.autoPlay, true, "legacy default autoPlay")
        try requireEqual(legacy.fitMode, .fill, "legacy default fit")
    }
}

runner.run("Smart Wallpaper timer automatically advances after the configured interval") {
    try runMainActorTest(timeout: 12) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotWallpaperTimer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstURL = root.appendingPathComponent("one.png")
        let secondURL = root.appendingPathComponent("two.png")
        try writeTestPNG(to: firstURL, red: 0.9)
        try writeTestPNG(to: secondURL, red: 0.1)

        let store = WallpaperStore(storeURL: root.appendingPathComponent("library.json"), autoStart: false)
        defer { store.stop() }
        try requireEqual(store.addImages(from: [firstURL, secondURL]), 2, "two photos for timer test")
        let initialID = store.currentImage?.id
        store.order = .sequential
        store.intervalSeconds = 5
        store.autoPlay = true
        store.isPaused = false
        store.start()
        try await Task.sleep(for: .seconds(6.3))
        try require(store.currentImage?.id != initialID, "slideshow timer should advance to the next photo")
    }
}

runner.run("Dynamic Island settings remain backward compatible with existing settings JSON") {
    let encoded = try JSONEncoder().encode(AppSettings())
    var object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] ?? [:]
    for key in ["dynamicIslandEnabled", "dynamicIslandHideWhenIdle", "dynamicIslandFullScreen", "dynamicIslandShowVolumeHUD", "dynamicIslandTuckUnderCamera"] {
        object.removeValue(forKey: key)
    }
    let legacyData = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyData)
    try requireEqual(decoded.isDynamicIslandEnabled, true, "island default enabled")
    try requireEqual(decoded.isDynamicIslandHideWhenIdle, false, "island default idle visibility")
    try requireEqual(decoded.isDynamicIslandFullScreen, false, "island default full-screen behavior")
    try requireEqual(decoded.isDynamicIslandShowVolumeHUD, true, "island default volume HUD")
    try requireEqual(decoded.isDynamicIslandTuckUnderCamera, true, "island should tuck compact state under notched camera housing")
    try requireEqual(decoded.activeDynamicIslandCompactSize, .balanced, "island default compact size")
    try requireEqual(decoded.activeDynamicIslandExpansionBehavior, .hoverAndClick, "island default expansion behavior")
    try requireEqual(decoded.activeDynamicIslandAnimationIntensity, .cinematic, "island default animation intensity")
    try requireEqual(decoded.isDynamicIslandImmersiveEnabled, true, "island default immersive mode")
    try requireEqual(decoded.orderedEnabledIslandModules, IslandWidgetModule.defaultOrder, "island default module order")

    var mutableSettings = decoded
    mutableSettings.moveIslandModule(.weather, offset: -1)
    try requireEqual(mutableSettings.orderedEnabledIslandModules.prefix(2).map(\.rawValue), ["weather", "music"], "module reordering")
    mutableSettings.setIslandModule(.weather, enabled: false)
    try require(!mutableSettings.isIslandModuleEnabled(.weather), "module toggle off")
}

runner.run("Dynamic Island anchors top-center and formats playback durations") {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 948)
    let frame = IslandLayout.anchoredFrame(size: IslandLayout.playingCompact, screenFrame: screen, visibleFrame: visible)
    try requireEqual(frame.midX, screen.midX, "island horizontal center")
    try requireEqual(frame.maxY, visible.maxY - IslandLayout.topMargin, "island top margin")
    try requireEqual(frame.size, IslandLayout.playingCompact, "island compact size")

    let tuckedFrame = IslandLayout.anchoredFrame(
        size: IslandLayout.playingCompact,
        screenFrame: screen,
        visibleFrame: visible,
        tuckUnderCamera: true
    )
    try requireEqual(tuckedFrame.midX, screen.midX, "tucked island horizontal center")
    try requireEqual(tuckedFrame.maxY, screen.maxY, "tucked island anchors flush to screen top")

    let notch = IslandNotchMetrics(hasNotch: true, width: 190, height: 34)
    let tuckedIdle = IslandLayout.compactSize(for: .idle, notch: notch, tuckUnderCamera: true)
    try require(tuckedIdle.width > notch.width, "tucked idle pill must be wider than the physical notch")
    let tuckedPlaying = IslandLayout.compactSize(for: .playing, notch: notch, tuckUnderCamera: true)
    try require(tuckedPlaying.width > notch.width + 100, "tucked playing pill must provide ear space around the notch")
    let tuckedBluetooth = IslandLayout.compactSize(for: .bluetooth, notch: notch, tuckUnderCamera: true)
    try require(tuckedBluetooth.width > notch.width + 100, "tucked bluetooth pill must provide ear space around the notch")
    let tuckedExpanded = IslandLayout.expandedSize(hasMedia: true, notch: notch, tuckUnderCamera: true)
    try require(tuckedExpanded.height > IslandLayout.expandedMusic.height, "tucked expanded island adds notch clearance")

    let microSize = IslandLayout.size(for: .micro, presentation: .playing, hasMedia: true, notch: notch, tuckUnderCamera: true, preset: .balanced)
    let expandedSize = IslandLayout.size(for: .expanded, presentation: .playing, hasMedia: true, notch: notch, tuckUnderCamera: true, preset: .balanced)
    let commandSize = IslandLayout.size(for: .commandCentre, presentation: .playing, hasMedia: true, notch: notch, tuckUnderCamera: true, preset: .balanced)
    let immersiveSize = IslandLayout.size(for: .immersive, presentation: .playing, hasMedia: true, notch: notch, tuckUnderCamera: true, preset: .balanced)
    try require(microSize.height < expandedSize.height && expandedSize.height < commandSize.height, "levels progress in height")
    try require(commandSize.width < immersiveSize.width, "immersive level is wider than command centre")
    let minimalCompact = IslandLayout.compactSize(for: .idle, notch: notch, tuckUnderCamera: true, preset: .minimal)
    let wideCompact = IslandLayout.compactSize(for: .idle, notch: notch, tuckUnderCamera: true, preset: .wide)
    try require(minimalCompact.width < wideCompact.width, "compact size presets adjust width")

    try requireEqual(BluetoothDeviceCategory.classify(name: "AirPods Pro"), .earbuds, "AirPods classification")
    try requireEqual(BluetoothDeviceCategory.classify(name: "Sony WH-1000XM5"), .headphones, "Headphones classification")
    try requireEqual(BluetoothDeviceCategory.classify(name: "Magic Keyboard"), .keyboard, "Keyboard classification")
    try requireEqual(BluetoothDeviceCategory.classify(name: "Logitech MX Master 3S"), .mouse, "Mouse classification")

    let earbuds = BluetoothDeviceInfo(
        id: "aa:bb:cc:dd:ee:ff",
        name: "AirPods Pro",
        address: "aa:bb:cc:dd:ee:ff",
        category: .earbuds,
        isConnected: true,
        isAudioDevice: true,
        isActiveAudioOutput: true,
        batteryPercent: nil,
        leftBatteryPercent: 80,
        rightBatteryPercent: 90,
        caseBatteryPercent: 65,
        canToggleConnection: true
    )
    try requireEqual(earbuds.bestBatteryPercent, 80, "bestBatteryPercent reports lowest earbud charge")
    try requireEqual(earbuds.batterySummary, "L 80% · R 90% · Case 65%", "earbuds battery summary formatting")

    try require(IslandLayout.expandedMusic.width > IslandLayout.playingCompact.width, "expanded island is wider")
    try require(IslandLayout.expandedMusic.height > IslandLayout.playingCompact.height, "expanded island is taller")
    try requireEqual(IslandTime.format(nil), "--:--", "nil time placeholder")
    try requireEqual(IslandTime.format(65), "1:05", "minute formatting")
    try requireEqual(IslandTime.format(3723), "1:02:03", "hour formatting")
    try requireEqual(IslandTime.format(-1), "--:--", "negative time rejection")
}

runner.run("Memories widget is registered with portrait dimensions and legacy layouts decode") {
    try require(WidgetKind.allCases.contains(.wallpaper), "wallpaper widget kind must be registered")
    try requireEqual(WidgetKind.wallpaper.title, "Memories", "wallpaper widget title")
    try require(WidgetKind.wallpaper.defaultSize.height > WidgetKind.wallpaper.defaultSize.width, "default frame must be portrait")
    try require(WidgetKind.wallpaper.minimumSize.height > WidgetKind.wallpaper.minimumSize.width, "minimum frame must be portrait")
    let legacyLayout = Data("""
    {"instances":[],"layouts":[],"mode":"floating","lastVisible":false}
    """.utf8)
    let decoded = try JSONDecoder().decode(WidgetLayoutDocument.self, from: legacyLayout)
    try require(decoded.wallpaperSeeded == nil, "legacy widget layout should decode without the new migration key")
}

runner.run("Aurora theme system covers all 10 themes and custom persistence") {
    try requireEqual(AuroraThemeKind.allCases.count, 10, "all 10 Aurora themes registered")
    for kind in AuroraThemeKind.allCases {
        let darkPalette = kind.palette(isDark: true)
        let lightPalette = kind.palette(isDark: false)
        try require(darkPalette.chartSeries.count >= 4, "chart series must include multiple series colors")
        try requireEqual(lightPalette.kind, kind, "light palette retains theme kind")
    }
    let custom = AuroraCustomThemeConfig(name: "Test Noir", accentHex: "#22D3EE", ambientGlowStrength: 0.9)
    let encoded = try JSONEncoder().encode(custom)
    let decodedCustom = try JSONDecoder().decode(AuroraCustomThemeConfig.self, from: encoded)
    try requireEqual(decodedCustom.ambientGlowStrength, 0.9, "custom theme glow strength persists")
    try requireEqual(decodedCustom.palette(isDark: true).kind, .custom, "custom palette preserves kind")
}

runner.run("Desktop Environment 3.0 covers 7 categories, size presets, and layout presets") {
    try requireEqual(WidgetCategory.allCases.count, 7, "7 widget categories required")
    for category in WidgetCategory.allCases {
        let matching = WidgetKind.allCases.filter { $0.category == category }
        try require(!matching.isEmpty, "every category \(category.rawValue) has at least one widget")
    }
    try require(WidgetKind.allCases.contains(.analogClock), "analogClock widget kind must be registered")
    try requireEqual(WidgetKind.analogClock.category, .timeProductivity, "analogClock maps to Time & Productivity")
    try requireEqual(AnalogDialStyle.allCases.count, 3, "analog clock supports 3 watch dials")
    try require(WidgetKind.allCases.count >= 30, "expanded modular widget library registered")

    let smallSize = WidgetSizePreset.small.size(for: .clock)
    let xlSize = WidgetSizePreset.extraLarge.size(for: .clock)
    try require(xlSize.width > smallSize.width && xlSize.height >= smallSize.height, "XL preset must exceed S preset")
    try require(smallSize.width >= WidgetKind.clock.minimumSize.width, "size preset respects minimum width")

    let presetWidgets = WidgetEngine.arrangedPresetInstances(for: .productivity)
    try require(!presetWidgets.isEmpty, "preset layout generates active instances")
    try require(presetWidgets.contains(where: { $0.kind == .tasks }), "productivity preset includes tasks")
}

runner.run("WidgetPanelController snap-to-grid and magnetic edge alignment align frames accurately") {
    let neighbor = CGRect(x: 100, y: 200, width: 300, height: 220)
    // Near neighbor's minX (within 6pt < 10pt threshold) and near grid
    let candidate = CGRect(x: 106, y: 500, width: 280, height: 200)
    let snapped = WidgetPanelController.snappedFrame(candidate, gridSize: 16, magneticTargets: [neighbor], snapThreshold: 10)
    try requireEqual(snapped.origin.x, 100, "magnetic alignment snaps left edge cleanly to neighbor minX")

    let gridOnly = WidgetPanelController.snappedFrame(CGRect(x: 23, y: 39, width: 200, height: 200), gridSize: 16, magneticTargets: [], snapThreshold: 0)
    try requireEqual(gridOnly.origin.x, 16, "grid snaps x=23 to nearest 16pt multiple")
    try requireEqual(gridOnly.origin.y, 32, "grid snaps y=39 to nearest 16pt multiple")
}

runner.run("Unit converter, moon phase, year progress, and habit streak tracker are accurate") {
    let tempF = UnitConverterEngine.convert(100, from: "°C", to: "°F", category: .temperature)
    try require(abs(tempF - 212.0) < 0.01, "100C converts to 212F")
    let gbToMb = UnitConverterEngine.convert(2, from: "GB", to: "MB", category: .data)
    try require(abs(gbToMb - 2048.0) < 0.01, "2GB converts to 2048MB")

    let moon = MoonPhaseCalculator.phaseInfo(for: Date())
    try require(!moon.name.isEmpty, "moon phase name computed")
    try require((0...100).contains(moon.illuminationPercent), "moon illumination bounded 0...100")

    let yearStats = YearProgressWidget.computeStats(for: Date())
    try require(yearStats.totalDaysInYear >= 365 && yearStats.totalDaysInYear <= 366, "valid year length")
    try require(yearStats.yearFraction > 0 && yearStats.yearFraction <= 1.0, "year fraction in (0, 1]")

    let cal = Calendar.current
    let today = Date()
    let yday = cal.date(byAdding: .day, value: -1, to: today)!
    let habit = DesktopHabitItem(
        title: "Read 20m",
        completedDayKeys: [DesktopHabitItem.dayKey(for: yday), DesktopHabitItem.dayKey(for: today)]
    )
    try requireEqual(habit.currentStreak(asOf: today), 2, "two consecutive completed days equal 2-day streak")
}

runner.run("AIWidgetCommandRouter and SmartDesktop DayPeriod parse local intents") {
    let matched = AIWidgetCommandRouter.matchedWidgetKinds(in: "show my calendar and tasks with cpu and memory usage")
    try require(matched.contains(.calendar), "matches calendar")
    try require(matched.contains(.tasks), "matches tasks")
    try require(matched.contains(.system), "matches system monitor")

    let matchedAnalog = AIWidgetCommandRouter.matchedWidgetKinds(in: "show analog clock")
    try require(matchedAnalog.contains(.analogClock), "matches dedicated analog clock command")
    try requireEqual(AIWidgetCommandRouter.extractFirstInt(from: "create pomodoro timer for 50 minutes"), 50, "extracts timer duration")
    try requireEqual(AIWidgetCommandRouter.extractCityName(from: "Show the weather for Jaipur"), "Jaipur", "extracts city name")
    try requireEqual(AIWidgetCommandRouter.extractCountdownTitle(from: "Add a countdown for my next exam"), "Next Exam", "extracts countdown title")

    var comps = DateComponents(year: 2026, month: 6, day: 15, hour: 9)
    let morningDate = Calendar.current.date(from: comps)!
    try requireEqual(DayPeriod.current(for: morningDate), .morning, "9am maps to morning schedule")
    comps.hour = 20
    let eveningDate = Calendar.current.date(from: comps)!
    try requireEqual(DayPeriod.current(for: eveningDate), .evening, "8pm maps to evening schedule")
}

runner.run("Security hardening blocks SSRF, enforces HTTPS for AI providers, and protects credentials") {
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://127.0.0.1:42877/health")!), "blocks loopback IPv4")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://localhost:8080")!), "blocks localhost")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://169.254.169.254/latest/meta-data/")!), "blocks cloud metadata")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://192.168.1.1/")!), "blocks RFC1918 192.168/16")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://10.0.0.1/")!), "blocks RFC1918 10/8")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://100.64.0.1/")!), "blocks CGNAT shared address space")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://[::1]/")!), "blocks IPv6 loopback")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://[fc00::1]/")!), "blocks IPv6 unique-local addresses")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://[fe80::1]/")!), "blocks IPv6 link-local addresses")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "http://[::ffff:127.0.0.1]/")!), "blocks IPv4-mapped loopback IPv6")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "https://unresolvable-host.invalid/")!), "fails closed when DNS resolution fails")
    try require(!URLSafetyValidator.isSafePublicWebURL(URL(string: "file:///etc/passwd")!), "blocks file scheme")
    try require(URLSafetyValidator.isSafePublicWebURL(URL(string: "https://1.1.1.1/")!), "allows public IP")

    var rejectedRemoteHTTP = false
    do { _ = try OpenAIProvider(baseURL: "http://api.example.com/v1") }
    catch { rejectedRemoteHTTP = true }
    try require(rejectedRemoteHTTP, "remote OpenAI provider must reject cleartext HTTP")
    _ = try OpenAIProvider(baseURL: "http://127.0.0.1:11434/v1")
    _ = try OpenAIProvider(baseURL: "https://api.openai.com/v1")

    var rejectedRemoteOllamaHTTP = false
    do { _ = try OllamaProvider(baseURL: "http://ollama.example.com") }
    catch { rejectedRemoteOllamaHTTP = true }
    try require(rejectedRemoteOllamaHTTP, "remote Ollama endpoint must reject cleartext HTTP")
    _ = try OllamaProvider(baseURL: "http://127.0.0.1:11434")
    _ = try OllamaProvider(baseURL: "http://localhost:11434")
    _ = try OllamaProvider(baseURL: "https://ollama.example.com")

    let byName = AgentToolCatalog.descriptor(
        for: .openApplication,
        arguments: .object(["name": .string("Safari")])
    )
    try require(!byName.requiresConfirmation, "opening an installed app by name remains low friction")
    let byPath = AgentToolCatalog.descriptor(
        for: .openApplication,
        arguments: .object(["path": .string("/Applications/Safari.app")])
    )
    try require(byPath.requiresConfirmation && byPath.risk == .high, "explicit .app paths require high-risk confirmation")
    for tool in [AgentToolName.listDirectory, .readFile, .fetchWebPage] {
        let descriptor = AgentToolCatalog.descriptor(for: tool)
        try require(descriptor.requiresConfirmation, "\(tool.rawValue) must require confirmation before sending data to AI")
        try require(descriptor.risk == .medium, "\(tool.rawValue) must be marked sensitive")
    }

    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("MacPilotCredTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let credURL = tempDir.appendingPathComponent(".credentials.json")
    let testAccount = "selftest-account-\(UUID().uuidString)"
    try KeychainStore.set("secret-test-value", account: testAccount, storeURL: credURL)
    try requireEqual(KeychainStore.value(account: testAccount, storeURL: credURL), "secret-test-value", "credential store round-trips value")
    try requirePermissions(0o700, at: tempDir, "credential directory must be owner-only 0700")
    try requirePermissions(0o600, at: credURL, "credential store file must be owner-only 0600")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDir.path)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: credURL.path)
    try KeychainStore.set("secret-test-value-updated", account: testAccount, storeURL: credURL)
    try requirePermissions(0o700, at: tempDir, "credential directory permissions must be reasserted")
    try requirePermissions(0o600, at: credURL, "credential file permissions must be reasserted")
    KeychainStore.delete(account: testAccount, storeURL: credURL)
    try requireEqual(KeychainStore.value(account: testAccount, storeURL: credURL), nil, "credential store deletes value")
}

runner.run("Private storage, bounded process output, and clipboard privacy helpers enforce constraints") {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("MacPilotPrivateTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }

    let jsonURL = root.appendingPathComponent("nested/settings.json")
    let store = JSONFileStore<[String: String]>(url: jsonURL)
    try require(store.save(["mode": "safe"]), "JSONFileStore saves value")
    try requirePermissions(0o700, at: root.appendingPathComponent("nested"), "new private JSON directory must be 0700")
    try requirePermissions(0o600, at: jsonURL, "saved JSON file must be 0600")

    let pipe = Pipe()
    let writer = pipe.fileHandleForWriting
    let reader = pipe.fileHandleForReading
    let writeGroup = DispatchGroup()
    writeGroup.enter()
    DispatchQueue.global(qos: .userInitiated).async {
        writer.write(Data(repeating: 0x41, count: 600_000))
        try? writer.close()
        writeGroup.leave()
    }
    let retained = BoundedPipeReader.read(from: reader, maximumBytes: 4_096)
    writeGroup.wait()
    try requireEqual(retained.count, 4_096, "bounded pipe reader retains only the configured maximum")
    try require(retained.allSatisfy { $0 == 0x41 }, "bounded pipe reader preserves leading bytes")

    let sensitiveItem = SensitivePasteboard.makeItem(for: "sensitive-token-value")
    let types = Set(sensitiveItem.types.map(\.rawValue))
    try require(types.contains(SensitivePasteboard.concealedType.rawValue), "sensitive pasteboard sets ConcealedType")
    try require(types.contains(SensitivePasteboard.transientType.rawValue), "sensitive pasteboard sets TransientType")
    try requireEqual(sensitiveItem.string(forType: .string), "sensitive-token-value", "sensitive pasteboard preserves string value")
}

runner.run("Clipboard history stays memory-only and directory permissions are reasserted") {
    try runMainActorTest {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilotDesktopWidgetsTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)

        let legacyJSON = """
        {"worldClockZoneIDs":[],"countdowns":[],"habits":[],"dailyGoals":[],"dailyGoalsCompleted":[],"clipHistory":[{"id":"00000000-0000-0000-0000-000000000001","text":"legacy secret","copiedAt":0}],"droppedFilePaths":[],"qrInputText":"https://example.com"}
        """
        let storeURL = directory.appendingPathComponent("desktop-widgets-data.json")
        try Data(legacyJSON.utf8).write(to: storeURL)
        let store = DesktopWidgetsStore(supportDirectory: directory)
        try require(store.clipHistory.isEmpty, "legacy persisted clipboard history must not be loaded")
        try requirePermissions(0o700, at: directory, "existing desktop-widget support directory must be 0700")
        store.stopClipboardMonitoring()
    }
}

runner.run("Communication providers classify WhatsApp call snapshots and format durations") {
    let incomingVoice = WhatsAppProvider.classifyCallSnapshot(
        texts: ["Aarav Mehta", "Incoming voice call", "End-to-end encrypted"],
        buttons: ["Answer", "Decline"],
        hasActiveMic: false
    )
    try requireEqual(incomingVoice?.phase, .incoming, "classifies incoming voice phase")
    try requireEqual(incomingVoice?.mediaKind, .voice, "classifies voice media kind")
    try requireEqual(incomingVoice?.callerName, "Aarav Mehta", "extracts caller name")

    let incomingVideo = WhatsAppProvider.classifyCallSnapshot(
        texts: ["Priya Sharma", "Incoming video call"],
        buttons: ["Accept", "Reject"],
        hasActiveMic: false
    )
    try requireEqual(incomingVideo?.phase, .incoming, "classifies incoming video phase")
    try requireEqual(incomingVideo?.mediaKind, .video, "classifies video media kind")

    let activeMuted = WhatsAppProvider.classifyCallSnapshot(
        texts: ["Aarav Mehta", "03:42"],
        buttons: ["Unmute", "End Call"],
        hasActiveMic: true
    )
    try requireEqual(activeMuted?.phase, .active, "classifies active call")
    try requireEqual(activeMuted?.isMuted, true, "detects muted state from Unmute button")

    let missed = WhatsAppProvider.classifyCallSnapshot(
        texts: ["Priya Sharma", "Missed voice call"],
        buttons: [],
        hasActiveMic: false
    )
    try requireEqual(missed?.phase, .missed, "classifies missed call")

    let empty = WhatsAppProvider.classifyCallSnapshot(texts: ["Chats", "Search"], buttons: ["New chat"], hasActiveMic: false)
    try require(empty == nil, "idle WhatsApp window does not trigger false call")

    let start = Date(timeIntervalSince1970: 1_000)
    let call = CallActivity(
        id: "wa:1",
        provider: .whatsapp,
        appName: "WhatsApp",
        bundleIdentifier: "net.whatsapp.WhatsApp",
        callerName: "Aarav Mehta",
        callerDetail: nil,
        phase: .active,
        mediaKind: .voice,
        isMuted: false,
        startedAt: start,
        endedAt: nil,
        capabilities: CommunicationAppKind.whatsapp.declaredCapabilities,
        statusMessage: nil,
        requiresAccessibilityForControls: false
    )
    try requireEqual(call.formattedDuration(at: start.addingTimeInterval(125)), "02:05", "formats mm:ss duration")
    try requireEqual(call.formattedDuration(at: start.addingTimeInterval(3_661)), "1:01:01", "formats h:mm:ss duration")
    try requireEqual(call.callerInitials, "AM", "builds caller initials")
    try require(CommunicationAppKind.zoom.declaredCapabilities.contains(.detectActive), "zoom declares active detection")
    try require(CommunicationAppKind.faceTime.declaredCapabilities.contains(.canAnswer), "facetime declares answer capability")

    let callSize = IslandLayout.size(for: .expanded, presentation: .incomingCall, hasMedia: false, isCallFocused: true)
    try requireEqual(callSize, IslandLayout.expandedCall, "expanded incoming call uses call layout")
}

runner.run("Universal streaming parsers and browser extension bridge merge and enforce origin rules") {
    let hotstar = MediaProbeParser.parseTab(
        url: URL(string: "https://www.jiohotstar.com/in/shows/live-match")!,
        tabTitle: "IND vs AUS Live - JioHotstar",
        windowIndex: 1,
        tabIndex: 2,
        isPlaying: true,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try requireEqual(hotstar?.source, .jioHotstar, "parses JioHotstar source")
    try requireEqual(hotstar?.title, "IND vs AUS Live", "cleans JioHotstar title suffix")
    try requireEqual(hotstar.map(VideoPlatform.detect(from:)), .jioHotstar, "detects JioHotstar platform")

    let kick = MediaProbeParser.parseTab(
        url: URL(string: "https://kick.com/streamer123")!,
        tabTitle: "Late Night Stream - Kick",
        windowIndex: 1,
        tabIndex: 3,
        isPlaying: true,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try requireEqual(kick?.source, .kick, "parses Kick source")
    try requireEqual(kick.map(VideoPlatform.detect(from:)), .kick, "detects Kick platform")

    let twitch = MediaProbeParser.parseTab(
        url: URL(string: "https://www.twitch.tv/esl_cs2")!,
        tabTitle: "ESL Major - Twitch",
        windowIndex: 1,
        tabIndex: 4,
        isPlaying: true,
        applicationName: "Firefox",
        bundleIdentifier: "org.mozilla.firefox"
    )
    try requireEqual(twitch?.source, .twitch, "parses Twitch source")
    try requireEqual(twitch.map(VideoPlatform.detect(from:)), .twitch, "detects Twitch platform")

    let badExt = BrowserExtensionMediaSession(
        id: "ext:chrome:99",
        tabId: 99,
        title: "Bad",
        url: "javascript:alert(1)",
        isPlaying: true
    )
    try require(badExt.toMediaPlayback() == nil, "rejects non-http(s) extension media URL")

    let ytNative = MediaProbeParser.parseTab(
        url: URL(string: "https://www.youtube.com/watch?v=wCVscd8e5rA")!,
        tabTitle: "TRY NOT TO LAUGH - YouTube",
        windowIndex: 1,
        tabIndex: 1,
        isPlaying: false,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )!
    let ytExt = BrowserExtensionMediaSession(
        id: "ext:chrome:1",
        tabId: 1,
        title: "TRY NOT TO LAUGH",
        artist: "Mumma Yaarr",
        platform: "YouTube",
        url: "https://www.youtube.com/watch?v=wCVscd8e5rA",
        artworkURL: "https://i.ytimg.com/vi/wCVscd8e5rA/hqdefault.jpg",
        position: 42,
        duration: 600,
        isPlaying: true,
        isMuted: false,
        playbackRate: 1.5,
        browserName: "Google Chrome",
        isActiveTab: true
    )
    let merged = VideoActivityManager.mergeNativeAndExtension(
        nativeCandidates: [ytNative],
        extensionEntries: [(ytExt, ytExt.toMediaPlayback()!)]
    )
    try requireEqual(merged.candidates.count, 1, "deduplicates matching native and extension YouTube tabs")
    try requireEqual(merged.candidates[0].duration, 600, "enriches native tab with extension duration")
    try requireEqual(merged.candidates[0].playbackRate, 1.5, "enriches native tab with extension playback speed")
    try requireEqual(merged.candidates[0].isPlaying, true, "updates playing state from extension")

    try require(
        LocalAgentServer.isAllowedHostAndOrigin(
            headers: ["host": "127.0.0.1:42877", "origin": "chrome-extension://abcdef"],
            path: "/v1/media/browser-state",
            method: "POST"
        ),
        "allows chrome-extension origin on browser media endpoint"
    )
    try require(
        LocalAgentServer.isAllowedHostAndOrigin(
            headers: ["host": "127.0.0.1:42877", "origin": "moz-extension://12345"],
            path: "/v1/media/browser-state",
            method: "POST"
        ),
        "allows moz-extension origin on browser media endpoint"
    )
    try require(
        !LocalAgentServer.isAllowedHostAndOrigin(
            headers: ["host": "127.0.0.1:42877", "origin": "chrome-extension://abcdef"],
            path: "/v1/tools/execute",
            method: "POST"
        ),
        "blocks extension origin from tool execution endpoint"
    )
    try require(
        !LocalAgentServer.isAllowedHostAndOrigin(
            headers: ["host": "127.0.0.1:42877", "origin": "https://evil.example"],
            path: "/v1/media/browser-state",
            method: "POST"
        ),
        "blocks arbitrary web origin on browser media endpoint"
    )
    try require(
        !LocalAgentServer.isAllowedHostAndOrigin(
            headers: ["host": "rebind.evil.example:42877"],
            path: "/v1/media/browser-state",
            method: "POST"
        ),
        "blocks DNS-rebinding Host header"
    )
}

runner.run("JioHotstar and Kick live stream probes clean titles and disable seek/speed") {
    let hotstarLiveRow = [
        "1", "2", "https://www.jiohotstar.com/in/sports/cricket/match-live",
        "Watch IND vs AUS - Watch Live on JioHotstar", "JioHotstar", "", "",
        "120", "Infinity", "1", "video", "1", "0", "0", "1", "1"
    ].joined(separator: "\u{1F}")
    let parsedHotstar = MediaProbeParser.parse(
        output: hotstarLiveRow,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try requireEqual(parsedHotstar?.source, .jioHotstar, "parses JioHotstar live row")
    try requireEqual(parsedHotstar?.title, "IND vs AUS", "strips Watch prefix and Watch Live on JioHotstar suffix")
    try requireEqual(parsedHotstar?.isLive, true, "marks JioHotstar Infinity duration as live")
    try requireEqual(parsedHotstar?.duration, nil, "clears finite duration on live stream")
    try requireEqual(parsedHotstar?.canSeek, false, "disables seek on live JioHotstar stream")
    try requireEqual(parsedHotstar?.canAdjustSpeed, false, "disables speed control on live JioHotstar stream")
    try requireEqual(parsedHotstar?.canPlayPause, true, "keeps play/pause enabled on live JioHotstar stream")
    try requireEqual(parsedHotstar?.canMute, true, "keeps mute enabled on live JioHotstar stream")
    try requireEqual(parsedHotstar?.canFullscreen, true, "keeps fullscreen enabled on live JioHotstar stream")

    let kickLiveRow = [
        "1", "3", "https://kick.com/coolstreamer",
        "Late Night Coding Live | Kick", "coolstreamer", "", "",
        "45", "Infinity", "1", "video", "1", "0", "0", "1", "1"
    ].joined(separator: "\u{1F}")
    let parsedKick = MediaProbeParser.parse(
        output: kickLiveRow,
        applicationName: "Google Chrome",
        bundleIdentifier: "com.google.Chrome"
    )
    try requireEqual(parsedKick?.source, .kick, "parses Kick live row")
    try requireEqual(parsedKick?.title, "Late Night Coding", "strips Live | Kick suffix")
    try requireEqual(parsedKick?.isLive, true, "marks Kick Infinity duration as live")
    try requireEqual(parsedKick?.canSeek, false, "disables seek on live Kick stream")
    try requireEqual(parsedKick?.isActiveBrowserTab, true, "parses active tab flag at index 15")

    let kickExtLive = BrowserExtensionMediaSession(
        id: "ext:firefox:7",
        tabId: 7,
        title: "Chill Ranked",
        artist: "StreamerX",
        platform: "Kick",
        url: "https://kick.com/streamerx",
        duration: nil,
        isPlaying: true,
        browserName: "Firefox",
        isLive: true
    )
    let extPlayback = kickExtLive.toMediaPlayback()
    try requireEqual(extPlayback?.source, .kick, "extension maps Kick source")
    try requireEqual(extPlayback?.isLive, true, "extension preserves live flag")
    try requireEqual(extPlayback?.canSeek, false, "extension disables seek on Kick live")
    try requireEqual(extPlayback?.canAdjustSpeed, false, "extension disables speed on Kick live")
    try requireEqual(extPlayback?.canPlayPause, true, "extension enables play/pause on Kick live")
    try requireEqual(extPlayback?.canMute, true, "extension enables mute on Kick live")
    try requireEqual(extPlayback?.canFullscreen, true, "extension enables fullscreen on Kick live")
}

runner.run("Local agent server enforces auth and approval-gated tools") {
    try runAgentServerIntegrationTest()
}

print("\n\(runner.passed) passed, \(runner.skipped) skipped, \(runner.failed) failed")
if runner.failed > 0 { exit(1) }
