import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WidgetGalleryTab: String, CaseIterable, Identifiable {
    case catalog = "Catalog"
    case desktop = "Active"
    case layouts = "Layouts"
    case themes = "Themes"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .catalog: return "square.grid.2x2.fill"
        case .desktop: return "macwindow.on.rectangle"
        case .layouts: return "rectangle.3.group.fill"
        case .themes: return "paintpalette.fill"
        }
    }
}

enum CatalogFilter: Hashable, Identifiable {
    case all
    case favorites
    case recent
    case category(WidgetCategory)

    var id: String {
        switch self {
        case .all: return "all"
        case .favorites: return "favorites"
        case .recent: return "recent"
        case .category(let cat): return cat.rawValue
        }
    }

    var title: String {
        switch self {
        case .all: return "All Widgets"
        case .favorites: return "Favorites"
        case .recent: return "Recent"
        case .category(let cat): return cat.rawValue
        }
    }

    var symbol: String {
        switch self {
        case .all: return "sparkles.rectangle.stack"
        case .favorites: return "star.fill"
        case .recent: return "clock.arrow.circlepath"
        case .category(let cat): return cat.symbol
        }
    }
}

struct WidgetGalleryView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var widgetEngine: WidgetEngine
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var auroraTheme: AuroraThemeManager
    @EnvironmentObject private var weather: WeatherService
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var media: MediaService
    @EnvironmentObject private var stocks: StocksService
    @EnvironmentObject private var smartDesktop: SmartDesktopService

    private var _selectedTab = State<WidgetGalleryTab>(initialValue: .catalog)
    private var selectedTab: WidgetGalleryTab {
        get { _selectedTab.wrappedValue }
        nonmutating set { _selectedTab.wrappedValue = newValue }
    }

    private var _filter = State<CatalogFilter>(initialValue: .all)
    private var filter: CatalogFilter {
        get { _filter.wrappedValue }
        nonmutating set { _filter.wrappedValue = newValue }
    }

    private var _searchText = State(initialValue: "")
    private var searchText: String {
        get { _searchText.wrappedValue }
        nonmutating set { _searchText.wrappedValue = newValue }
    }
    private var searchBinding: Binding<String> { _searchText.projectedValue }

    private var _preAddKind = State<WidgetKind?>(initialValue: nil)
    private var preAddKind: WidgetKind? {
        get { _preAddKind.wrappedValue }
        nonmutating set { _preAddKind.wrappedValue = newValue }
    }
    private var preAddBinding: Binding<WidgetKind?> { _preAddKind.projectedValue }

    private var _editingInstance = State<WidgetInstance?>(initialValue: nil)
    private var editingInstance: WidgetInstance? {
        get { _editingInstance.wrappedValue }
        nonmutating set { _editingInstance.wrappedValue = newValue }
    }
    private var editingBinding: Binding<WidgetInstance?> { _editingInstance.projectedValue }

    private var _selectedGroupFilter = State<String?>(initialValue: nil)
    private var selectedGroupFilter: String? {
        get { _selectedGroupFilter.wrappedValue }
        nonmutating set { _selectedGroupFilter.wrappedValue = newValue }
    }

    private var _layoutName = State(initialValue: "")
    private var layoutName: String {
        get { _layoutName.wrappedValue }
        nonmutating set { _layoutName.wrappedValue = newValue }
    }
    private var layoutNameBinding: Binding<String> { _layoutName.projectedValue }

    private var _renamingLayout = State<SavedWidgetLayout?>(initialValue: nil)
    private var renamingLayout: SavedWidgetLayout? {
        get { _renamingLayout.wrappedValue }
        nonmutating set { _renamingLayout.wrappedValue = newValue }
    }
    private var renameBinding: Binding<SavedWidgetLayout?> { _renamingLayout.projectedValue }

    private var _renameDraft = State(initialValue: "")
    private var renameDraft: String {
        get { _renameDraft.wrappedValue }
        nonmutating set { _renameDraft.wrappedValue = newValue }
    }
    private var renameDraftBinding: Binding<String> { _renameDraft.projectedValue }

    private var _customPresetName = State(initialValue: "")
    private var customPresetName: String {
        get { _customPresetName.wrappedValue }
        nonmutating set { _customPresetName.wrappedValue = newValue }
    }
    private var customPresetNameBinding: Binding<String> { _customPresetName.projectedValue }

    private var _layoutStatus = State<String?>(initialValue: nil)
    private var layoutStatus: String? {
        get { _layoutStatus.wrappedValue }
        nonmutating set { _layoutStatus.wrappedValue = newValue }
    }

    var body: some View {
        let palette = auroraTheme.currentPalette
        VStack(alignment: .leading, spacing: 14) {
            headerBar(palette: palette)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .catalog:
                        catalogContent(palette: palette)
                    case .desktop:
                        desktopManagerContent(palette: palette)
                    case .layouts:
                        layoutsContent(palette: palette)
                    case .themes:
                        themesContent(palette: palette)
                    }
                }
                .padding(.bottom, 22)
            }
        }
        .padding(20)
        .sheet(item: preAddBinding) { kind in
            WidgetPreAddConfigurationSheet(kind: kind) { customName, sizePreset, accentHex, bgStyle, opacity, locked, pinned, group in
                let instance = widgetEngine.addConfigured(
                    kind: kind,
                    sizePreset: sizePreset,
                    customName: customName,
                    accentHex: accentHex,
                    backgroundStyle: bgStyle,
                    opacity: opacity,
                    isLocked: locked,
                    isPinnedOnTop: pinned,
                    groupName: group
                )
                if !widgetEngine.isVisible { widgetEngine.showAll() } else { widgetEngine.open(instanceID: instance.id) }
                appModel.globalMessage = "\(instance.displayName) added to desktop"
            }
            .environmentObject(appModel)
            .environmentObject(auroraTheme)
            .environment(\.auroraPalette, palette)
        }
        .sheet(item: editingBinding) { instance in
            WidgetCustomizationSheet(instance: instance)
                .environmentObject(widgetEngine)
                .environmentObject(auroraTheme)
                .environment(\.auroraPalette, palette)
        }
        .sheet(item: renameBinding) { layout in
            VStack(alignment: .leading, spacing: 14) {
                Text("Rename Layout")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                TextField("Layout name", text: renameDraftBinding)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { renamingLayout = nil }.buttonStyle(PillButtonStyle())
                    Button("Save") {
                        widgetEngine.renameLayout(id: layout.id, to: renameDraft)
                        renamingLayout = nil
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 320)
        }
    }

    // MARK: - Top Header

    private func headerBar(palette: AuroraThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Widget Marketplace")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                        AuroraBadgePill(text: "AURORA 3.0", symbol: "sparkles", tint: palette.cyanHighlight)
                    }
                    Text("Modular macOS desktop widgets, curated workspace presets, and adaptive themes")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()

                Picker("Placement", selection: Binding(
                    get: { settingsStore.settings.widgetPlacementMode },
                    set: { appModel.setWidgetMode($0) }
                )) {
                    ForEach(WidgetPlacementMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)

                Button {
                    widgetEngine.toggleVisibility()
                } label: {
                    Label(
                        widgetEngine.isVisible ? "Hide Desktop" : "Show Desktop",
                        systemImage: widgetEngine.isVisible ? "eye.slash" : "eye.fill"
                    )
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }

            HStack(spacing: 8) {
                ForEach(WidgetGalleryTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            if tab == .desktop {
                                Text("\(widgetEngine.enabledInstances.count)")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(palette.accentPrimary.opacity(0.22), in: Capsule())
                            }
                        }
                        .foregroundStyle(isSelected ? .white : palette.textSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            isSelected
                                ? AnyShapeStyle(LinearGradient(colors: [palette.accentPrimary, palette.accentSecondary], startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(palette.surfaceElevated.opacity(0.65)),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().strokeBorder(isSelected ? palette.borderRim : palette.borderSubtle, lineWidth: 0.75)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if selectedTab == .catalog {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        TextField("Search widgets, features, tags…", text: searchBinding)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .rounded))
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .frame(width: 240)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay { Capsule().strokeBorder(palette.borderSubtle, lineWidth: 0.75) }
                }
            }
        }
    }

    // MARK: - Tab 1: Marketplace Catalog

    @ViewBuilder
    private func catalogContent(palette: AuroraThemePalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(.all, count: WidgetKind.allCases.count, palette: palette)
                filterPill(.favorites, count: widgetEngine.favoriteKinds.count, palette: palette)
                filterPill(.recent, count: widgetEngine.recentKinds.count, palette: palette)

                Divider().frame(height: 18).opacity(0.35)

                ForEach(WidgetCategory.allCases) { category in
                    let count = WidgetKind.allCases.filter { $0.category == category }.count
                    filterPill(.category(category), count: count, palette: palette)
                }
            }
            .padding(.vertical, 2)
        }

        if searchText.isEmpty && filter == .all {
            if !widgetEngine.favoriteKinds.isEmpty {
                quickShelfSection(
                    title: "Favorites",
                    symbol: "star.fill",
                    tint: palette.warmAccent,
                    kinds: widgetEngine.favoriteKinds,
                    palette: palette
                )
            }
            if !widgetEngine.recentKinds.isEmpty {
                quickShelfSection(
                    title: "Recently Used",
                    symbol: "clock.arrow.circlepath",
                    tint: palette.cyanHighlight,
                    kinds: widgetEngine.recentKinds,
                    palette: palette
                )
            }
        }

        let categoriesToShow: [WidgetCategory] = {
            switch filter {
            case .category(let cat): return [cat]
            default: return WidgetCategory.allCases
            }
        }()

        let filteredAll = matchedCatalogKinds()

        if filteredAll.isEmpty {
            AuroraStatusEmptyView(
                symbol: "magnifyingglass",
                title: "No widgets match \"\(searchText)\"",
                message: "Try another keyword or clear your filter to browse all categories.",
                actionTitle: "Show All Widgets"
            ) {
                searchText = ""
                filter = .all
            }
            .frame(height: 240)
            .background { AuroraWidgetSurface(cornerRadius: 18) }
        } else {
            ForEach(categoriesToShow) { category in
                let kinds = filteredAll.filter { $0.category == category }
                if !kinds.isEmpty {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 8) {
                            Image(systemName: category.symbol)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: category.accentHex))
                                .frame(width: 24, height: 24)
                                .background(Color(hex: category.accentHex).opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(category.rawValue)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                Text(category.subtitle)
                                    .font(.system(size: 10, design: .rounded))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            AuroraBadgePill(text: "\(kinds.count)", tint: Color(hex: category.accentHex))
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 14)], spacing: 14) {
                            ForEach(kinds) { kind in
                                marketplaceCard(kind: kind, palette: palette)
                            }
                        }
                    }
                }
            }
        }
    }

    private func filterPill(_ target: CatalogFilter, count: Int, palette: AuroraThemePalette) -> some View {
        let selected = filter == target
        return Button {
            withAnimation(.easeOut(duration: 0.18)) { filter = target }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: target.symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(target.title)
                    .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(selected ? .white.opacity(0.85) : palette.textTertiary)
            }
            .foregroundStyle(selected ? .white : palette.textSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                selected ? palette.accentPrimary.opacity(0.88) : palette.surfaceElevated.opacity(0.65),
                in: Capsule()
            )
            .overlay { Capsule().strokeBorder(selected ? palette.borderRim : palette.borderSubtle, lineWidth: 0.7) }
        }
        .buttonStyle(.plain)
    }

    private func quickShelfSection(
        title: String,
        symbol: String,
        tint: Color,
        kinds: [WidgetKind],
        palette: AuroraThemePalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(tint)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(kinds) { kind in
                        Button {
                            preAddKind = kind
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: kind.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(hex: kind.category.accentHex))
                                    .frame(width: 28, height: 28)
                                    .background(Color(hex: kind.category.accentHex).opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(kind.title)
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(kind.category.rawValue)
                                        .font(.system(size: 9, design: .rounded))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(palette.cyanHighlight)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(palette.surfaceElevated.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(palette.borderSubtle, lineWidth: 0.75)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func marketplaceCard(kind: WidgetKind, palette: AuroraThemePalette) -> some View {
        let catAccent = Color(hex: kind.category.accentHex)
        let activeCount = widgetEngine.instances.filter { $0.kind == kind }.count
        let isFav = widgetEngine.isFavorite(kind)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(catAccent.opacity(0.18))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(catAccent.opacity(0.35), lineWidth: 0.7) }
                    Image(systemName: kind.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(catAccent)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(kind.title)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                        if let badge = kind.badgeText {
                            AuroraBadgePill(text: badge, tint: palette.cyanHighlight)
                        }
                    }
                    Text("\(kind.category.rawValue) · \(Int(kind.defaultSize.width))×\(Int(kind.defaultSize.height))")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer(minLength: 4)

                Button {
                    widgetEngine.toggleFavorite(kind)
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isFav ? palette.warmAccent : palette.textTertiary)
                        .padding(6)
                        .background(palette.surfaceSubtle, in: Circle())
                }
                .buttonStyle(.plain)
                .help(isFav ? "Remove from Favorites" : "Add to Favorites")
            }

            // Live miniature metric preview tailored per widget kind
            marketplacePreviewStrip(kind: kind, accent: catAccent, palette: palette)

            Text(kind.shortDescription)
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)
                .frame(minHeight: 28, alignment: .topLeading)

            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(kind.supportedSizes) { preset in
                        Text(preset.shortLabel)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4))
                    }
                }

                if activeCount > 0 {
                    AuroraBadgePill(text: "\(activeCount) ACTIVE", tint: .green)
                }

                Spacer()

                Button("Configure") {
                    preAddKind = kind
                }
                .buttonStyle(PillButtonStyle())

                Button {
                    let instance = widgetEngine.add(kind: kind)
                    if !widgetEngine.isVisible { widgetEngine.showAll() } else { widgetEngine.open(instanceID: instance.id) }
                    appModel.globalMessage = "\(kind.title) added"
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .padding(14)
        .background {
            AuroraWidgetSurface(cornerRadius: 17, accent: catAccent, backgroundStyle: .auroraGlass, opacityLevel: 0.96, borderOpacity: 0.9)
        }
        .auroraHoverLift(1.01)
    }

    private func marketplacePreviewStrip(kind: WidgetKind, accent: Color, palette: AuroraThemePalette) -> some View {
        HStack(spacing: 10) {
            previewContent(for: kind, accent: accent, palette: palette)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .background(palette.surfaceBase.opacity(0.62), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(palette.borderSubtle, lineWidth: 0.7)
        }
    }

    @ViewBuilder
    private func previewContent(for kind: WidgetKind, accent: Color, palette: AuroraThemePalette) -> some View {
        switch kind {
        case .clock:
            Text(Date().formatted(.dateTime.hour().minute().second()))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            Spacer()
            AuroraBadgePill(text: "DIGITAL HUD", tint: accent)
        case .analogClock:
            ZStack {
                Circle()
                    .strokeBorder(palette.borderRim, lineWidth: 1.4)
                    .background(Circle().fill(palette.surfaceElevated))
                Capsule().fill(palette.textPrimary).frame(width: 2, height: 11).offset(y: -4.5)
                Capsule().fill(palette.cyanHighlight).frame(width: 1.2, height: 13).offset(y: -5).rotationEffect(.degrees(75))
                Circle().fill(palette.cyanHighlight).frame(width: 4, height: 4)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Chrono · Bauhaus · Orbital")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Text("Sweep & quartz dials + date window")
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
        case .weather:
            if let snap = weather.snapshot {
                Image(systemName: WeatherCode.symbol(snap.current.weatherCode))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 18))
                Text(snap.current.temperatureCelsius.temperature(in: settingsStore.settings.weatherUnit))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text(snap.locationName)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            } else {
                Image(systemName: "cloud.sun.fill").foregroundStyle(accent)
                Text("Live Open-Meteo Forecast")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
        case .system:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("CPU").font(.system(size: 8, weight: .bold)).foregroundStyle(palette.textTertiary)
                    Text("\(Int(system.metrics.cpuPercent.rounded()))%")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.cyanHighlight)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("MEMORY").font(.system(size: 8, weight: .bold)).foregroundStyle(palette.textTertiary)
                    Text("\(Int(system.metrics.memoryPercent.rounded()))%")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.accentPrimary)
                }
                Spacer()
                AuroraLineChart(values: Array(system.metrics.cpuHistory.suffix(12)), color: accent)
                    .frame(width: 90, height: 28)
            }
        case .media:
            if let np = media.nowPlaying {
                Image(systemName: np.isPlaying ? "waveform" : "play.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(np.title.isEmpty ? "Ready for playback" : np.title)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(np.artist.isEmpty ? "Apple Music · Spotify · Browsers" : np.artist)
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                Text("Apple Music · Spotify · Browsers")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        case .stocks:
            if let first = stocks.quotes.first {
                VStack(alignment: .leading, spacing: 1) {
                    Text(first.symbol).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(palette.textPrimary)
                    Text(String(format: "%.2f", first.price)).font(.system(size: 10, design: .rounded)).foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Text(String(format: "%+.2f%%", first.changePercent))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(first.changePercent >= 0 ? .green : .red)
            } else {
                Image(systemName: kind.symbol).foregroundStyle(accent)
                Text("Real Watchlist & Market Feed")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
        case .worldClock:
            Image(systemName: "globe.asia.australia.fill").foregroundStyle(accent)
            Text("NYC · LDN · TYO · IST")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Text("MULTI-TZ")
                .font(.system(size: 9, weight: .bold)).foregroundStyle(accent)
        case .yearProgress:
            let yrStats = YearProgressWidget.computeStats(for: Date())
            AuroraRingGauge(progress: yrStats.yearFraction, valueText: "\(Int(yrStats.yearFraction * 100))%", label: "YEAR", lineWidth: 3)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(yrStats.daysRemaining) days left in \(yrStats.year)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Text("Day \(yrStats.dayOfYear) of \(yrStats.totalDaysInYear)")
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
        case .batteryHealth:
            Image(systemName: "battery.100.bolt").foregroundStyle(.green)
            Text("IOKit Battery Health & Cycles")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
        case .cryptoWatch:
            Image(systemName: "bitcoinsign.circle.fill").foregroundStyle(palette.warmAccent)
            Text("BTC · ETH · SOL · XRP")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
        case .airQuality:
            let moon = MoonPhaseCalculator.phaseInfo()
            Image(systemName: moon.symbol).foregroundStyle(palette.warmAccent)
            Text("Open-Meteo AQI & \(moon.name)")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
        default:
            Image(systemName: kind.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
            Text(kind.tags.prefix(3).map { "#\($0)" }.joined(separator: "  "))
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
        }
    }

    private func matchedCatalogKinds() -> [WidgetKind] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pool: [WidgetKind]
        switch filter {
        case .all: pool = WidgetKind.allCases
        case .favorites: pool = widgetEngine.favoriteKinds
        case .recent: pool = widgetEngine.recentKinds
        case .category(let cat): pool = WidgetKind.allCases.filter { $0.category == cat }
        }
        guard !query.isEmpty else { return pool }
        return pool.filter { kind in
            kind.title.lowercased().contains(query)
                || kind.shortDescription.lowercased().contains(query)
                || kind.category.rawValue.lowercased().contains(query)
                || kind.tags.contains(where: { $0.lowercased().contains(query) })
        }
    }

    // MARK: - Tab 2: Active Desktop Widgets

    @ViewBuilder
    private func desktopManagerContent(palette: AuroraThemePalette) -> some View {
        let groups = widgetEngine.groupNames
        if !groups.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        selectedGroupFilter = nil
                    } label: {
                        Text("All Groups (\(widgetEngine.instances.count))")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(selectedGroupFilter == nil ? palette.accentPrimary : palette.surfaceElevated, in: Capsule())
                            .foregroundStyle(selectedGroupFilter == nil ? .white : palette.textSecondary)
                    }
                    .buttonStyle(.plain)

                    ForEach(groups, id: \.self) { group in
                        HStack(spacing: 6) {
                            Button {
                                selectedGroupFilter = selectedGroupFilter == group ? nil : group
                            } label: {
                                Text(group)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                            }
                            .buttonStyle(.plain)

                            Button {
                                widgetEngine.setGroupEnabled(group, enabled: true)
                            } label: { Image(systemName: "eye") }
                            .buttonStyle(.plain).help("Show all in \(group)")

                            Button {
                                widgetEngine.setGroupEnabled(group, enabled: false)
                            } label: { Image(systemName: "eye.slash") }
                            .buttonStyle(.plain).help("Hide all in \(group)")
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(selectedGroupFilter == group ? .white : palette.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(selectedGroupFilter == group ? palette.accentPrimary : palette.surfaceElevated, in: Capsule())
                    }
                }
            }
        }

        let filteredInstances = widgetEngine.instances.filter { inst in
            guard let selectedGroupFilter else { return true }
            return inst.resolvedGroupName == selectedGroupFilter
        }

        if filteredInstances.isEmpty {
            AuroraStatusEmptyView(
                symbol: "macwindow.badge.plus",
                title: "No desktop widgets",
                message: "Add widgets from the Catalog tab or apply a curated Layout Preset."
            )
            .frame(height: 220)
            .background { AuroraWidgetSurface(cornerRadius: 18) }
        } else {
            VStack(spacing: 10) {
                ForEach(filteredInstances) { instance in
                    installedWidgetRow(instance: instance, palette: palette)
                }
            }
        }
    }

    private func installedWidgetRow(instance: WidgetInstance, palette: AuroraThemePalette) -> some View {
        let accent = palette.resolvedAccent(overrideHex: instance.accentHex)
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accent.opacity(0.16))
                Image(systemName: instance.kind.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(instance.displayName)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    AuroraBadgePill(text: instance.resolvedSizePreset.shortLabel, tint: palette.cyanHighlight)
                    if let group = instance.resolvedGroupName {
                        AuroraBadgePill(text: group, tint: palette.accentSecondary)
                    }
                }
                Text("\(instance.kind.title) · \(Int(instance.width))×\(Int(instance.height)) · \(instance.resolvedBackgroundStyle.title) · \(Int(instance.resolvedOpacity * 100))%")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            Button {
                widgetEngine.togglePinOnTop(id: instance.id)
            } label: {
                Image(systemName: instance.resolvedPinnedOnTop ? "pin.fill" : "pin")
                    .foregroundStyle(instance.resolvedPinnedOnTop ? palette.cyanHighlight : palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(palette.surfaceSubtle, in: Circle())
            }
            .buttonStyle(.plain)
            .help(instance.resolvedPinnedOnTop ? "Unpin above windows" : "Pin above windows")

            Button {
                widgetEngine.toggleLock(id: instance.id)
            } label: {
                Image(systemName: instance.resolvedLocked ? "lock.fill" : "lock.open")
                    .foregroundStyle(instance.resolvedLocked ? palette.warmAccent : palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(palette.surfaceSubtle, in: Circle())
            }
            .buttonStyle(.plain)
            .help(instance.resolvedLocked ? "Unlock position" : "Lock position")

            Toggle("", isOn: Binding(
                get: { instance.isEnabled },
                set: { widgetEngine.setEnabled(id: instance.id, enabled: $0) }
            ))
            .labelsHidden()

            Button("Customize") { editingInstance = instance }
                .buttonStyle(PillButtonStyle())

            Button(role: .destructive) {
                widgetEngine.remove(id: instance.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.red.opacity(0.85))
                    .padding(7)
                    .background(Color.red.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background {
            AuroraWidgetSurface(cornerRadius: 15, accent: accent, opacityLevel: 0.94, borderOpacity: 0.85)
        }
    }

    // MARK: - Tab 3: Layouts & Snap Alignment

    @ViewBuilder
    private func layoutsContent(palette: AuroraThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Desktop Layout Presets")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 290), spacing: 12)], spacing: 12) {
                ForEach(DesktopLayoutPresetKind.allCases.filter { $0 != .custom }) { preset in
                    let isActive = widgetEngine.activePresetKind == preset
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: preset.symbol)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.cyanHighlight)
                                .frame(width: 30, height: 30)
                                .background(palette.cyanHighlight.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(preset.title)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                Text("Theme: \(preset.recommendedTheme.title)")
                                    .font(.system(size: 9.5, design: .rounded))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            if isActive {
                                AuroraBadgePill(text: "ACTIVE", tint: .green)
                            }
                        }
                        Text(preset.subtitle)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)

                        HStack(spacing: 8) {
                            Button("Apply Widgets") {
                                _ = widgetEngine.applyPreset(preset)
                                if !widgetEngine.isVisible { widgetEngine.showAll() }
                                appModel.globalMessage = "\(preset.title) layout applied"
                            }
                            .buttonStyle(PillButtonStyle())

                            Button("Widgets + Theme") {
                                _ = widgetEngine.applyPreset(preset)
                                auroraTheme.selectTheme(preset.recommendedTheme)
                                if !widgetEngine.isVisible { widgetEngine.showAll() }
                                appModel.globalMessage = "\(preset.title) environment activated"
                            }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        }
                    }
                    .padding(13)
                    .background {
                        AuroraWidgetSurface(cornerRadius: 16, borderOpacity: isActive ? 1.5 : 0.85, isHovered: isActive)
                    }
                }
            }
        }

        smartDesktopCard(palette: palette)

        // Alignment & Snap Controls
        VStack(alignment: .leading, spacing: 12) {
            Text("Grid, Magnetic Alignment & Global Opacity")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)

            HStack(spacing: 18) {
                Toggle("Snap to grid when dragging", isOn: Binding(
                    get: { settingsStore.settings.isWidgetSnapToGridEnabled },
                    set: {
                        settingsStore.settings.isWidgetSnapToGridEnabled = $0
                        widgetEngine.applySnapAndMagneticSettings(
                            snapToGrid: $0,
                            gridSize: settingsStore.settings.activeWidgetGridSize,
                            magneticAlignment: settingsStore.settings.isWidgetMagneticAlignmentEnabled
                        )
                    }
                ))
                Toggle("Magnetic edge alignment", isOn: Binding(
                    get: { settingsStore.settings.isWidgetMagneticAlignmentEnabled },
                    set: {
                        settingsStore.settings.isWidgetMagneticAlignmentEnabled = $0
                        widgetEngine.applySnapAndMagneticSettings(
                            snapToGrid: settingsStore.settings.isWidgetSnapToGridEnabled,
                            gridSize: settingsStore.settings.activeWidgetGridSize,
                            magneticAlignment: $0
                        )
                    }
                ))
            }
            .font(.system(size: 11.5, weight: .medium, design: .rounded))

            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Grid Step: \(Int(settingsStore.settings.activeWidgetGridSize)) pt")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                    Slider(
                        value: Binding(
                            get: { settingsStore.settings.activeWidgetGridSize },
                            set: {
                                settingsStore.settings.activeWidgetGridSize = $0
                                widgetEngine.applySnapAndMagneticSettings(
                                    snapToGrid: settingsStore.settings.isWidgetSnapToGridEnabled,
                                    gridSize: $0,
                                    magneticAlignment: settingsStore.settings.isWidgetMagneticAlignmentEnabled
                                )
                            }
                        ),
                        in: 8...48,
                        step: 4
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Desktop Widget Opacity: \(Int(settingsStore.settings.activeWidgetGlobalOpacity * 100))%")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                    Slider(
                        value: Binding(
                            get: { settingsStore.settings.activeWidgetGlobalOpacity },
                            set: { settingsStore.settings.activeWidgetGlobalOpacity = $0 }
                        ),
                        in: 0.35...1.0
                    )
                }
            }
        }
        .padding(14)
        .background { AuroraWidgetSurface(cornerRadius: 16) }

        // Saved Custom Layouts
        VStack(alignment: .leading, spacing: 11) {
            Text("Saved Layouts")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)

            HStack(spacing: 10) {
                TextField("New layout name…", text: layoutNameBinding)
                    .textFieldStyle(.roundedBorder)
                Button("Save Current") {
                    widgetEngine.saveLayout(name: layoutName)
                    layoutName = ""
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(layoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Arrange Grid") { widgetEngine.resetPositions() }.buttonStyle(PillButtonStyle())
                Button("Reset Defaults") { widgetEngine.resetAll() }.buttonStyle(PillButtonStyle())
                Button("Export JSON") { exportLayout() }.buttonStyle(PillButtonStyle())
                Button("Import JSON") { importLayout() }.buttonStyle(PillButtonStyle())
            }

            if let layoutStatus {
                Text(layoutStatus)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.cyanHighlight)
            }

            ForEach(widgetEngine.layouts) { layout in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(layout.name)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                        Text("\(layout.instances.count) widgets · Saved \(layout.savedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Button("Apply") { widgetEngine.applyLayout(id: layout.id) }.buttonStyle(PillButtonStyle(prominent: true))
                    Button("Duplicate") { widgetEngine.duplicateLayout(id: layout.id) }.buttonStyle(PillButtonStyle())
                    Button("Rename") {
                        renameDraft = layout.name
                        renamingLayout = layout
                    }
                    .buttonStyle(PillButtonStyle())
                    Button("Delete", role: .destructive) { widgetEngine.deleteLayout(id: layout.id) }.buttonStyle(PillButtonStyle())
                }
                .padding(11)
                .background(palette.surfaceElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
            }
        }
        .padding(14)
        .background { AuroraWidgetSurface(cornerRadius: 16) }
    }

    private func smartDesktopCard(palette: AuroraThemePalette) -> some View {
        let suggestions = smartDesktop.contextualSuggestions()
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Image(systemName: smartDesktop.currentPeriod.symbol)
                            .foregroundStyle(palette.warmAccent)
                        Text("Smart Desktop Behaviour")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                        AuroraBadgePill(text: smartDesktop.currentPeriod.rawValue.uppercased(), tint: palette.cyanHighlight)
                    }
                    Text("Optional time-based layouts, adaptive Aurora themes, focus mode, and workspace fade")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Button(smartDesktop.isFocusModeActive ? "Exit Focus Mode" : "Focus Mode") {
                    smartDesktop.setFocusMode(!smartDesktop.isFocusModeActive)
                }
                .buttonStyle(PillButtonStyle(prominent: smartDesktop.isFocusModeActive))
            }

            HStack(spacing: 16) {
                Toggle("Enable Smart Desktop", isOn: Binding(
                    get: { settingsStore.settings.isSmartDesktopEnabled },
                    set: {
                        settingsStore.settings.isSmartDesktopEnabled = $0
                        smartDesktop.evaluateSchedule(force: $0)
                    }
                ))
                Toggle("Auto theme by time of day", isOn: Binding(
                    get: { settingsStore.settings.isSmartDesktopAutoThemeSchedule },
                    set: {
                        settingsStore.settings.isSmartDesktopAutoThemeSchedule = $0
                        smartDesktop.evaluateSchedule(force: $0)
                    }
                ))
                Toggle("Auto layout routine", isOn: Binding(
                    get: { settingsStore.settings.isSmartDesktopAutoLayoutByTime },
                    set: {
                        settingsStore.settings.isSmartDesktopAutoLayoutByTime = $0
                        smartDesktop.evaluateSchedule(force: $0)
                    }
                ))
                Toggle("Fade when app focused", isOn: Binding(
                    get: { settingsStore.settings.isSmartDesktopFadeWhenBusy },
                    set: {
                        settingsStore.settings.isSmartDesktopFadeWhenBusy = $0
                        smartDesktop.evaluateSchedule(force: false)
                    }
                ))
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CONTEXTUAL RECOMMENDATIONS")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(palette.textTertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions) { suggestion in
                                Button {
                                    _ = widgetEngine.ensureVisibleWidget(kind: suggestion.kind)
                                    appModel.globalMessage = "Shown \(suggestion.kind.title)"
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: suggestion.kind.symbol)
                                            .foregroundStyle(palette.cyanHighlight)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(suggestion.kind.title)
                                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(suggestion.reason)
                                                .font(.system(size: 8.5, design: .rounded))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Image(systemName: "plus.circle.fill")
                                            .foregroundStyle(palette.accentPrimary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(palette.surfaceElevated.opacity(0.78), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background { AuroraWidgetSurface(cornerRadius: 16) }
    }

    // MARK: - Tab 4: Aurora Themes Studio (10 Themes)

    @ViewBuilder
    private func themesContent(palette: AuroraThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacPilot Aurora Visual Presets")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    Text("Coordinate desktop surfaces, typography contrast, ambient glow, borders, and graph spectra")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Toggle("Auto Light / Dark", isOn: Binding(
                    get: { settingsStore.settings.isAuroraAutoAdaptAppearance },
                    set: { auroraTheme.setAutoAdapt($0) }
                ))
                Toggle("Ambient Lighting", isOn: Binding(
                    get: { settingsStore.settings.isAuroraAmbientLightingEnabled },
                    set: { settingsStore.settings.isAuroraAmbientLightingEnabled = $0 }
                ))
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 195, maximum: 250), spacing: 12)], spacing: 12) {
                ForEach(AuroraThemeKind.allCases) { kind in
                    let preview = kind.palette(
                        isDark: settingsStore.settings.isAuroraAutoAdaptAppearance ? auroraTheme.isSystemDarkAppearance : true,
                        customConfig: settingsStore.settings.activeAuroraCustomTheme
                    )
                    let selected = settingsStore.settings.activeAuroraThemeKind == kind

                    Button {
                        auroraTheme.selectTheme(kind)
                        appModel.globalMessage = "\(kind.title) theme applied"
                    } label: {
                        VStack(alignment: .leading, spacing: 9) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [preview.surfaceBase, preview.surfaceElevated],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(selected ? preview.cyanHighlight : preview.borderRim, lineWidth: selected ? 1.5 : 0.8)
                                    }
                                HStack(spacing: 6) {
                                    Circle().fill(preview.accentPrimary).frame(width: 14, height: 14)
                                    Circle().fill(preview.accentSecondary).frame(width: 14, height: 14)
                                    Circle().fill(preview.cyanHighlight).frame(width: 14, height: 14)
                                    Circle().fill(preview.warmAccent).frame(width: 14, height: 14)
                                    Spacer()
                                    Image(systemName: kind.symbol)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(preview.cyanHighlight)
                                }
                                .padding(.horizontal, 10)
                            }
                            .frame(height: 46)

                            HStack {
                                Text(kind.title)
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                if selected {
                                    AuroraBadgePill(text: "ACTIVE", tint: preview.cyanHighlight)
                                }
                            }
                            Text(kind.subtitle)
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(2)
                        }
                        .padding(11)
                        .background(palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(selected ? palette.cyanHighlight.opacity(0.75) : palette.borderSubtle, lineWidth: selected ? 1.3 : 0.75)
                        }
                    }
                    .buttonStyle(.plain)
                    .auroraHoverLift(1.015)
                }
            }
        }
        .padding(14)
        .background { AuroraWidgetSurface(cornerRadius: 16) }

        // Custom Theme Editor & Saved Presets
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Theme Studio")
                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)

            let custom = settingsStore.settings.activeAuroraCustomTheme
            HStack(spacing: 14) {
                colorHexField(title: "Base Surface", hex: custom.surfaceHex) { hex in
                    var updated = settingsStore.settings.activeAuroraCustomTheme
                    updated.surfaceHex = hex
                    auroraTheme.updateCustomTheme(updated)
                }
                colorHexField(title: "Elevated Card", hex: custom.elevatedSurfaceHex) { hex in
                    var updated = settingsStore.settings.activeAuroraCustomTheme
                    updated.elevatedSurfaceHex = hex
                    auroraTheme.updateCustomTheme(updated)
                }
                colorHexField(title: "Primary Accent", hex: custom.accentHex) { hex in
                    var updated = settingsStore.settings.activeAuroraCustomTheme
                    updated.accentHex = hex
                    auroraTheme.updateCustomTheme(updated)
                }
                colorHexField(title: "Secondary Accent", hex: custom.secondaryAccentHex) { hex in
                    var updated = settingsStore.settings.activeAuroraCustomTheme
                    updated.secondaryAccentHex = hex
                    auroraTheme.updateCustomTheme(updated)
                }
                colorHexField(title: "Cyan Highlight", hex: custom.cyanHex) { hex in
                    var updated = settingsStore.settings.activeAuroraCustomTheme
                    updated.cyanHex = hex
                    auroraTheme.updateCustomTheme(updated)
                }
            }

            HStack(spacing: 12) {
                TextField("Custom preset name…", text: customPresetNameBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Button("Save Custom Theme") {
                    auroraTheme.saveCurrentCustomPreset(name: customPresetName)
                    customPresetName = ""
                    appModel.globalMessage = "Custom theme preset saved"
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                Spacer()
            }

            let savedThemes = settingsStore.settings.savedAuroraCustomThemes ?? []
            if !savedThemes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(savedThemes) { saved in
                            HStack(spacing: 8) {
                                Circle().fill(Color(hex: saved.config.accentHex)).frame(width: 10, height: 10)
                                Text(saved.config.name)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                Button("Apply") { auroraTheme.applySavedCustomPreset(saved) }
                                    .buttonStyle(PillButtonStyle())
                                Button { auroraTheme.deleteSavedCustomPreset(id: saved.id) } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated, in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(14)
        .background { AuroraWidgetSurface(cornerRadius: 16) }
    }

    private func colorHexField(title: String, hex: String, onChange: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(hex: hex))
                    .frame(width: 18, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.25), lineWidth: 0.7))
                TextField("#Hex", text: Binding(
                    get: { hex },
                    set: { onChange($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10.5, design: .monospaced))
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Import / Export

    private func exportLayout() {
        guard let data = widgetEngine.exportData() else {
            layoutStatus = "Could not serialize layout data."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MacPilot-Layout.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                layoutStatus = "Exported to \(url.lastPathComponent)"
            } catch {
                layoutStatus = error.localizedDescription
            }
        }
    }

    private func importLayout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                try widgetEngine.importData(data)
                layoutStatus = "Imported layout from \(url.lastPathComponent)"
            } catch {
                layoutStatus = error.localizedDescription
            }
        }
    }
}

// MARK: - Pre-Add Widget Configuration Sheet

private struct WidgetPreAddConfigurationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.auroraPalette) private var palette
    let kind: WidgetKind
    let onAdd: (String?, WidgetSizePreset, String?, WidgetBackgroundStyle, Double, Bool, Bool, String?) -> Void

    private var _customName = State(initialValue: "")
    private var customName: String {
        get { _customName.wrappedValue }
        nonmutating set { _customName.wrappedValue = newValue }
    }
    private var customNameBinding: Binding<String> { _customName.projectedValue }

    private var _selectedSize = State<WidgetSizePreset>(initialValue: .medium)
    private var selectedSize: WidgetSizePreset {
        get { _selectedSize.wrappedValue }
        nonmutating set { _selectedSize.wrappedValue = newValue }
    }
    private var sizeBinding: Binding<WidgetSizePreset> { _selectedSize.projectedValue }

    private var _accentHex = State(initialValue: "")
    private var accentHex: String {
        get { _accentHex.wrappedValue }
        nonmutating set { _accentHex.wrappedValue = newValue }
    }

    private var _backgroundStyle = State<WidgetBackgroundStyle>(initialValue: .auroraGlass)
    private var backgroundStyle: WidgetBackgroundStyle {
        get { _backgroundStyle.wrappedValue }
        nonmutating set { _backgroundStyle.wrappedValue = newValue }
    }
    private var bgStyleBinding: Binding<WidgetBackgroundStyle> { _backgroundStyle.projectedValue }

    private var _opacity = State(initialValue: 1.0)
    private var opacity: Double {
        get { _opacity.wrappedValue }
        nonmutating set { _opacity.wrappedValue = newValue }
    }
    private var opacityBinding: Binding<Double> { _opacity.projectedValue }

    private var _isLocked = State(initialValue: false)
    private var isLocked: Bool {
        get { _isLocked.wrappedValue }
        nonmutating set { _isLocked.wrappedValue = newValue }
    }
    private var lockedBinding: Binding<Bool> { _isLocked.projectedValue }

    private var _isPinnedOnTop = State(initialValue: false)
    private var isPinnedOnTop: Bool {
        get { _isPinnedOnTop.wrappedValue }
        nonmutating set { _isPinnedOnTop.wrappedValue = newValue }
    }
    private var pinnedBinding: Binding<Bool> { _isPinnedOnTop.projectedValue }

    private var _groupName = State(initialValue: "")
    private var groupName: String {
        get { _groupName.wrappedValue }
        nonmutating set { _groupName.wrappedValue = newValue }
    }
    private var groupBinding: Binding<String> { _groupName.projectedValue }

    private let accentOptions = ["", "#5E8BFF", "#8B5CF6", "#38BDF8", "#10B981", "#F59E0B", "#EC4899", "#E2E8F0"]

    var body: some View {
        let previewAccent = accentHex.isEmpty ? Color(hex: kind.category.accentHex) : Color(hex: accentHex)
        let targetSize = selectedSize.size(for: kind)

        HStack(spacing: 18) {
            // Left Live Scaled Preview
            VStack(spacing: 10) {
                HStack {
                    AuroraBadgePill(text: "LIVE PREVIEW", tint: previewAccent)
                    Spacer()
                    Text("\(Int(targetSize.width)) × \(Int(targetSize.height)) pt")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }

                ZStack {
                    WidgetRenderer(kind: kind)
                        .frame(width: targetSize.width, height: targetSize.height)
                        .scaleEffect(previewScale(for: targetSize))
                        .frame(width: 240, height: 240)
                        .allowsHitTesting(false)
                }
                .background {
                    AuroraWidgetSurface(
                        cornerRadius: 18,
                        accent: previewAccent,
                        backgroundStyle: backgroundStyle,
                        opacityLevel: opacity
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .frame(width: 260)

            // Right Configuration Controls
            VStack(alignment: .leading, spacing: 12) {
                Text("Configure \(kind.title)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))

                TextField("Custom display label (optional)", text: customNameBinding)
                    .textFieldStyle(.roundedBorder)

                Picker("Widget Size", selection: sizeBinding) {
                    ForEach(kind.supportedSizes) { preset in
                        Text("\(preset.shortLabel) (\(preset.title))").tag(preset)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Surface Material", selection: bgStyleBinding) {
                    ForEach(WidgetBackgroundStyle.allCases) { Text($0.title).tag($0) }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Accent Color")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                    HStack(spacing: 8) {
                        ForEach(accentOptions, id: \.self) { option in
                            Button { accentHex = option } label: {
                                Circle()
                                    .fill(option.isEmpty ? Color(hex: kind.category.accentHex) : Color(hex: option))
                                    .frame(width: 20, height: 20)
                                    .overlay {
                                        if accentHex == option {
                                            Circle().stroke(.white, lineWidth: 2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Opacity: \(Int(opacity * 100))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                    Slider(value: opacityBinding, in: 0.3...1.0)
                }

                TextField("Group tag (e.g. Work, Trading, Focus)", text: groupBinding)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 14) {
                    Toggle("Pin above windows", isOn: pinnedBinding)
                    Toggle("Lock position", isOn: lockedBinding)
                }
                .font(.system(size: 11.5, design: .rounded))

                Spacer()

                HStack {
                    Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle())
                    Spacer()
                    Button("Add to Desktop") {
                        onAdd(
                            customName.isEmpty ? nil : customName,
                            selectedSize,
                            accentHex.isEmpty ? nil : accentHex,
                            backgroundStyle,
                            opacity,
                            isLocked,
                            isPinnedOnTop,
                            groupName.isEmpty ? nil : groupName
                        )
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
            .frame(width: 320)
        }
        .padding(22)
    }

    private func previewScale(for size: CGSize) -> CGFloat {
        min(220 / max(1, size.width), 220 / max(1, size.height))
    }
}

// MARK: - Existing Instance Customization Sheet

private struct WidgetCustomizationSheet: View {
    @EnvironmentObject private var widgetEngine: WidgetEngine
    @Environment(\.dismiss) private var dismiss
    let instance: WidgetInstance

    private var _name = State(initialValue: "")
    private var name: String {
        get { _name.wrappedValue }
        nonmutating set { _name.wrappedValue = newValue }
    }
    private var nameBinding: Binding<String> { _name.projectedValue }

    private var _accentHex = State(initialValue: "")
    private var accentHex: String {
        get { _accentHex.wrappedValue }
        nonmutating set { _accentHex.wrappedValue = newValue }
    }
    private var accentBinding: Binding<String> { _accentHex.projectedValue }

    private var _sizePreset = State<WidgetSizePreset>(initialValue: .medium)
    private var sizePreset: WidgetSizePreset {
        get { _sizePreset.wrappedValue }
        nonmutating set { _sizePreset.wrappedValue = newValue }
    }
    private var sizeBinding: Binding<WidgetSizePreset> { _sizePreset.projectedValue }

    private var _backgroundStyle = State<WidgetBackgroundStyle>(initialValue: .auroraGlass)
    private var backgroundStyle: WidgetBackgroundStyle {
        get { _backgroundStyle.wrappedValue }
        nonmutating set { _backgroundStyle.wrappedValue = newValue }
    }
    private var bgStyleBinding: Binding<WidgetBackgroundStyle> { _backgroundStyle.projectedValue }

    private var _opacity = State(initialValue: 1.0)
    private var opacity: Double {
        get { _opacity.wrappedValue }
        nonmutating set { _opacity.wrappedValue = newValue }
    }
    private var opacityBinding: Binding<Double> { _opacity.projectedValue }

    private var _borderOpacity = State(initialValue: 1.0)
    private var borderOpacity: Double {
        get { _borderOpacity.wrappedValue }
        nonmutating set { _borderOpacity.wrappedValue = newValue }
    }
    private var borderBinding: Binding<Double> { _borderOpacity.projectedValue }

    private var _shadowIntensity = State(initialValue: 1.0)
    private var shadowIntensity: Double {
        get { _shadowIntensity.wrappedValue }
        nonmutating set { _shadowIntensity.wrappedValue = newValue }
    }
    private var shadowBinding: Binding<Double> { _shadowIntensity.projectedValue }

    private var _isLocked = State(initialValue: false)
    private var isLocked: Bool {
        get { _isLocked.wrappedValue }
        nonmutating set { _isLocked.wrappedValue = newValue }
    }
    private var lockedBinding: Binding<Bool> { _isLocked.projectedValue }

    private var _isPinnedOnTop = State(initialValue: false)
    private var isPinnedOnTop: Bool {
        get { _isPinnedOnTop.wrappedValue }
        nonmutating set { _isPinnedOnTop.wrappedValue = newValue }
    }
    private var pinnedBinding: Binding<Bool> { _isPinnedOnTop.projectedValue }

    private var _groupName = State(initialValue: "")
    private var groupName: String {
        get { _groupName.wrappedValue }
        nonmutating set { _groupName.wrappedValue = newValue }
    }
    private var groupBinding: Binding<String> { _groupName.projectedValue }

    init(instance: WidgetInstance) {
        self.instance = instance
        _name = State(initialValue: instance.customName ?? "")
        _accentHex = State(initialValue: instance.accentHex ?? "")
        _sizePreset = State(initialValue: instance.resolvedSizePreset)
        _backgroundStyle = State(initialValue: instance.resolvedBackgroundStyle)
        _opacity = State(initialValue: instance.resolvedOpacity)
        _borderOpacity = State(initialValue: instance.resolvedBorderOpacity)
        _shadowIntensity = State(initialValue: instance.resolvedShadowIntensity)
        _isLocked = State(initialValue: instance.resolvedLocked)
        _isPinnedOnTop = State(initialValue: instance.resolvedPinnedOnTop)
        _groupName = State(initialValue: instance.resolvedGroupName ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Customize \(instance.kind.title)")
                .font(.system(size: 16.5, weight: .bold, design: .rounded))

            TextField("Custom widget title", text: nameBinding).textFieldStyle(.roundedBorder)

            Picker("Size Preset", selection: sizeBinding) {
                ForEach(instance.kind.supportedSizes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            Picker("Surface Material", selection: bgStyleBinding) {
                ForEach(WidgetBackgroundStyle.allCases) { Text($0.title).tag($0) }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Opacity: \(Int(opacity * 100))%").font(.system(size: 10.5))
                    Slider(value: opacityBinding, in: 0.25...1.0)
                }
                VStack(alignment: .leading) {
                    Text("Border Glow: \(Int(borderOpacity * 100))%").font(.system(size: 10.5))
                    Slider(value: borderBinding, in: 0.0...1.8)
                }
            }

            VStack(alignment: .leading) {
                Text("Shadow Depth: \(Int(shadowIntensity * 100))%").font(.system(size: 10.5))
                Slider(value: shadowBinding, in: 0.0...1.5)
            }

            TextField("Accent Hex (empty = theme default)", text: accentBinding).textFieldStyle(.roundedBorder)
            TextField("Group tag (optional)", text: groupBinding).textFieldStyle(.roundedBorder)

            HStack(spacing: 16) {
                Toggle("Pin above windows", isOn: pinnedBinding)
                Toggle("Lock position", isOn: lockedBinding)
            }
            .font(.system(size: 11.5))

            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle())
                Spacer()
                Button("Save Changes") {
                    widgetEngine.updateCustomization(
                        id: instance.id,
                        name: name.isEmpty ? nil : name,
                        accentHex: accentHex.isEmpty ? nil : accentHex,
                        sizePreset: sizePreset,
                        opacity: opacity,
                        backgroundStyle: backgroundStyle,
                        borderOpacity: borderOpacity,
                        shadowIntensity: shadowIntensity,
                        isLocked: isLocked,
                        isPinnedOnTop: isPinnedOnTop,
                        groupName: groupName.isEmpty ? nil : groupName
                    )
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .padding(22)
        .frame(width: 400)
    }
}
