import SwiftUI

struct MarketsHubView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var stocks: StocksService
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if stocks.quotes.isEmpty && stocks.isLoading {
                    ProgressView("Fetching market data…").frame(maxWidth: .infinity).frame(height: 200)
                } else if stocks.quotes.isEmpty {
                    EmptyStateView(symbol: "chart.line.downtrend.xyaxis", title: "No live quotes", message: stocks.errorMessage ?? "Add ticker symbols in Settings and refresh. MacPilot never displays invented prices.")
                        .frame(height: 260).frame(maxWidth: .infinity).background(GlassBackground())
                    Button("Configure Watchlist") { appModel.selectedSection = .settings }.buttonStyle(PillButtonStyle(prominent: true))
                } else {
                    if stocks.usingCachedData { cachedBanner }
                    quotesGrid
                    newsSection
                }
                if let error = stocks.errorMessage, !stocks.quotes.isEmpty {
                    ErrorBanner(message: error) { Task { await stocks.refresh(symbols: settingsStore.settings.stockSymbols) } }
                }
                providerNote
            }
            .frame(maxWidth: 1100, alignment: .leading)
            .padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            SectionHeading(title: "Markets", subtitle: "Watchlist quotes and financial headlines from public providers.")
            Spacer()
            HStack(spacing: 9) {
                if let date = stocks.lastUpdated {
                    Text("Updated \(date.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                }
                Button { appModel.selectedSection = .settings } label: { Label("Watchlist", systemImage: "slider.horizontal.3") }.buttonStyle(PillButtonStyle())
                Button { Task { await stocks.refresh(symbols: settingsStore.settings.stockSymbols) } } label: {
                    Label(stocks.isLoading ? "Refreshing" : "Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle(prominent: true)).disabled(stocks.isLoading)
            }
        }
    }

    private var cachedBanner: some View {
        HStack {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(.orange)
            Text("Showing the last successful market snapshot. A refresh is required for current prices.")
                .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(9).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }

    private var quotesGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 11)], spacing: 11) {
            ForEach(stocks.quotes) { quote in
                QuoteCard(quote: quote)
            }
        }
    }

    private var newsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FINANCIAL HEADLINES").font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(.secondary)
            if stocks.news.isEmpty {
                Text("No headlines are currently cached. Headlines are not generated locally.")
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                VStack(spacing: 6) {
                    ForEach(stocks.news) { item in
                        Link(destination: item.link) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "newspaper.fill").foregroundStyle(appModel.accentColor).font(.system(size: 11)).padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(2)
                                    HStack(spacing: 6) {
                                        Text(item.source)
                                        if let date = item.publishedAt { Text("· \(date.formatted(date: .abbreviated, time: .shortened))") }
                                    }.font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                                    if !item.summary.isEmpty {
                                        Text(item.summary).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                            }
                            .padding(10)
                            .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var providerNote: some View {
        Text("Quotes: Yahoo Finance chart endpoint with Stooq fallback. Headlines: Yahoo Finance RSS. These public services may delay, rate-limit, block, or change their data without notice. MacPilot never generates substitute prices.")
            .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
    }
}

private struct QuoteCard: View {
    let quote: StockQuote
    private var positive: Bool { quote.change >= 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(quote.symbol).font(.system(size: 12, weight: .bold, design: .monospaced))
                    Text(quote.displayName).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: quote.isIndex ? "chart.bar.fill" : "building.2.fill")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            Text(priceText).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
            HStack(spacing: 6) {
                Image(systemName: positive ? "arrow.up.right" : "arrow.down.right")
                Text("\(positive ? "+" : "")\(String(format: "%.2f", quote.change))")
                Text("(\(positive ? "+" : "")\(String(format: "%.2f", quote.changePercent))%)")
            }
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(positive ? .green : .red)
            Text("Previous close \(String(format: "%.2f", quote.previousClose)) · \(quote.updatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(14)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder((positive ? Color.green : Color.red).opacity(0.12), lineWidth: 0.7))
    }

    private var priceText: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = quote.currency
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: quote.price))
            ?? "\(quote.currency) \(String(format: "%.2f", quote.price))"
    }
}
