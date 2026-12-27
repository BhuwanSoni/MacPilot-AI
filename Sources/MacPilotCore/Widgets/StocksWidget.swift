import SwiftUI

struct StocksWidget: View {
    @EnvironmentObject private var stocks: StocksService
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        GeometryReader { proxy in
            let layout = Layout(size: proxy.size)
            VStack(alignment: .leading, spacing: 5) {
                header
                if stocks.usingCachedData && !stocks.quotes.isEmpty {
                    cachedBadge
                }
                if stocks.quotes.isEmpty {
                    compactEmptyState
                } else {
                    quotesList(capacity: layout.quoteCapacity)
                    if layout.showsHeadline, let item = stocks.news.first {
                        headline(item)
                    }
                }
                if let error = stocks.errorMessage, !stocks.quotes.isEmpty {
                    compactError(error)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .task { await appModel.refreshStocksIfNeeded() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(appModel.accentColor)
            Text("Markets")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            Spacer(minLength: 4)
            if stocks.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.62).frame(width: 12, height: 12)
            } else if let date = stocks.lastUpdated {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 7.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            Button {
                Task { await stocks.refresh(symbols: settingsStore.settings.stockSymbols) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 17, height: 17)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(stocks.isLoading)
            .help("Refresh market quotes")
            .accessibilityLabel("Refresh market quotes")
        }
        .frame(height: 18)
    }

    private var cachedBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock.arrow.circlepath")
            Text("LAST SAVED SNAPSHOT")
        }
        .font(.system(size: 6.5, weight: .bold, design: .rounded))
        .tracking(0.5)
        .foregroundStyle(.orange)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.orange.opacity(0.10), in: Capsule())
        .accessibilityLabel("Showing the last saved market snapshot")
    }

    private func quotesList(capacity: Int) -> some View {
        let quotes = Array(stocks.quotes.filter(\.isRenderable).prefix(capacity))
        let rowHeight: CGFloat = capacity <= 3 ? 30 : 34
        return VStack(spacing: 4) {
            ForEach(quotes) { quote in
                quoteRow(quote, height: rowHeight)
            }
        }
    }

    private func quoteRow(_ quote: StockQuote, height: CGFloat) -> some View {
        let positive = quote.change >= 0
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(quote.symbol)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Text(quote.displayName)
                    .font(.system(size: 6.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 3)
            VStack(alignment: .trailing, spacing: 0) {
                Text(Self.priceText(quote))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("\(positive ? "+" : "")\(String(format: "%.2f", quote.changePercent))%")
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(positive ? Color.green : Color.red)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 7)
        .frame(height: height)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder((positive ? Color.green : Color.red).opacity(0.08), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(quote.displayName), \(Self.priceText(quote)), \(positive ? "up" : "down") \(String(format: "%.2f", abs(quote.changePercent))) percent")
    }

    private func headline(_ item: FinancialNewsItem) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: "newspaper.fill")
                .font(.system(size: 7))
                .foregroundStyle(appModel.accentColor)
                .padding(.top, 1)
            Text(item.title)
                .font(.system(size: 7.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }

    private var compactEmptyState: some View {
        VStack(spacing: 5) {
            Spacer(minLength: 0)
            Image(systemName: "chart.line.downtrend.xyaxis")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.secondary)
            Text(stocks.isLoading ? "Fetching quotes…" : "No live quotes")
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            if let error = stocks.errorMessage, !stocks.isLoading {
                Text(error)
                    .font(.system(size: 7, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            if !stocks.isLoading {
                Button("Open Markets") { appModel.selectedSection = .markets }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        LinearGradient(colors: [appModel.accentColor, Color(hex: "#8B5CF6")], startPoint: .leading, endPoint: .trailing),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.6))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func compactError(_ error: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(error).lineLimit(1)
        }
        .font(.system(size: 6.5, weight: .medium, design: .rounded))
        .foregroundStyle(.orange)
        .help(error)
    }

    private static func priceText(_ quote: StockQuote) -> String {
        let number = Self.priceFormatter.string(from: NSNumber(value: quote.price))
            ?? String(format: "%.2f", quote.price)
        return quote.currency.uppercased() == "USD" ? "$\(number)" : "\(quote.currency) \(number)"
    }

    private static let priceFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = true
        return formatter
    }()

    private struct Layout {
        let quoteCapacity: Int
        let showsHeadline: Bool

        init(size: CGSize) {
            let verticalPadding: CGFloat = 18
            let headerHeight: CGFloat = 18
            let sectionSpacing: CGFloat = 5
            let rowSpacing: CGFloat = 4
            let rowHeight: CGFloat = size.height < 230 ? 28 : (size.height < 320 ? 32 : 38)
            let showsHeadline = size.height >= 315
            let reserved = verticalPadding + headerHeight + sectionSpacing
                + (size.height < 230 ? 14 : 0)
                + (showsHeadline ? 34 : 0)
            let available = max(rowHeight, size.height - reserved)
            let capacity = max(1, min(6, Int((available + rowSpacing) / (rowHeight + rowSpacing))))
            self.quoteCapacity = capacity
            self.showsHeadline = showsHeadline
        }
    }
}
