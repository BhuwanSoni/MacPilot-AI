import AppKit
import SwiftUI

// MARK: - Aurora Theme Models

enum AuroraThemeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurora = "aurora"
    case midnight = "midnight"
    case cyberpunk = "cyberpunk"
    case minimalGlass = "minimal_glass"
    case arcticBlue = "arctic_blue"
    case deepSpace = "deep_space"
    case obsidian = "obsidian"
    case sunset = "sunset"
    case monochrome = "monochrome"
    case custom = "custom"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: return "Aurora"
        case .midnight: return "Midnight"
        case .cyberpunk: return "Cyberpunk"
        case .minimalGlass: return "Minimal Glass"
        case .arcticBlue: return "Arctic Blue"
        case .deepSpace: return "Deep Space"
        case .obsidian: return "Obsidian"
        case .sunset: return "Sunset"
        case .monochrome: return "Monochrome"
        case .custom: return "Custom Theme"
        }
    }

    var subtitle: String {
        switch self {
        case .aurora: return "Graphite, electric blue, violet & cyan rim"
        case .midnight: return "Deep sapphire surfaces with cool cobalt highlights"
        case .cyberpunk: return "Obsidian ink, restrained violet & cyber cyan"
        case .minimalGlass: return "Crisp frosted crystal glass with glacial tint"
        case .arcticBlue: return "Polar slate layers with crisp ice luminosity"
        case .deepSpace: return "Starlight indigo & ultraviolet cosmos depth"
        case .obsidian: return "Stealth carbon matte with titanium edges"
        case .sunset: return "Warm espresso graphite with amber-dusk glow"
        case .monochrome: return "Precision monochrome Ink & Silver telemetry"
        case .custom: return "Your personalized palette & lighting curve"
        }
    }

    var symbol: String {
        switch self {
        case .aurora: return "sparkles"
        case .midnight: return "moon.stars.fill"
        case .cyberpunk: return "bolt.horizontal.fill"
        case .minimalGlass: return "square.on.square.dashed"
        case .arcticBlue: return "snowflake"
        case .deepSpace: return "circle.hexagongrid.fill"
        case .obsidian: return "diamond.fill"
        case .sunset: return "sun.horizon.fill"
        case .monochrome: return "circle.lefthalf.filled"
        case .custom: return "slider.horizontal.3"
        }
    }

    func palette(
        isDark: Bool = true,
        customConfig: AuroraCustomThemeConfig = AuroraCustomThemeConfig()
    ) -> AuroraThemePalette {
        if self == .custom {
            return customConfig.palette(isDark: isDark)
        }
        switch (self, isDark) {
        case (.aurora, true):
            return AuroraThemePalette(
                kind: .aurora,
                isDark: true,
                surfaceBase: Color(hex: "#0D1018"),
                surfaceElevated: Color(hex: "#151A28"),
                surfaceSubtle: Color(hex: "#1D2436"),
                accentPrimary: Color(hex: "#5E8BFF"),
                accentSecondary: Color(hex: "#8B5CF6"),
                cyanHighlight: Color(hex: "#38BDF8"),
                warmAccent: Color(hex: "#F59E0B"),
                borderSubtle: Color.white.opacity(0.10),
                borderRim: Color.white.opacity(0.24),
                ambientTopGlow: Color(hex: "#5E8BFF").opacity(0.22),
                ambientBottomGlow: Color(hex: "#8B5CF6").opacity(0.16),
                shadowColor: Color.black.opacity(0.45),
                textPrimary: Color.white,
                textSecondary: Color.white.opacity(0.72),
                textTertiary: Color.white.opacity(0.44),
                chartSeries: [Color(hex: "#38BDF8"), Color(hex: "#5E8BFF"), Color(hex: "#8B5CF6"), Color(hex: "#F59E0B")],
                glassMaterialOpacity: 0.78
            )
        case (.aurora, false):
            return AuroraThemePalette(
                kind: .aurora,
                isDark: false,
                surfaceBase: Color(hex: "#EBF0FA"),
                surfaceElevated: Color.white.opacity(0.84),
                surfaceSubtle: Color(hex: "#DCE4F5"),
                accentPrimary: Color(hex: "#3B6BFF"),
                accentSecondary: Color(hex: "#7C3AED"),
                cyanHighlight: Color(hex: "#0284C7"),
                warmAccent: Color(hex: "#D97706"),
                borderSubtle: Color.black.opacity(0.09),
                borderRim: Color.white.opacity(0.75),
                ambientTopGlow: Color(hex: "#3B6BFF").opacity(0.14),
                ambientBottomGlow: Color(hex: "#7C3AED").opacity(0.10),
                shadowColor: Color.black.opacity(0.16),
                textPrimary: Color(hex: "#0F172A"),
                textSecondary: Color(hex: "#334155"),
                textTertiary: Color(hex: "#64748B"),
                chartSeries: [Color(hex: "#0284C7"), Color(hex: "#3B6BFF"), Color(hex: "#7C3AED"), Color(hex: "#D97706")],
                glassMaterialOpacity: 0.64
            )
        case (.midnight, _):
            return AuroraThemePalette(
                kind: .midnight,
                isDark: true,
                surfaceBase: Color(hex: "#080D1A"),
                surfaceElevated: Color(hex: "#10182E"),
                surfaceSubtle: Color(hex: "#172240"),
                accentPrimary: Color(hex: "#4F7CFF"),
                accentSecondary: Color(hex: "#6366F1"),
                cyanHighlight: Color(hex: "#60A5FA"),
                warmAccent: Color(hex: "#FBBF24"),
                borderSubtle: Color(hex: "#93C5FD").opacity(0.11),
                borderRim: Color(hex: "#BFDBFE").opacity(0.24),
                ambientTopGlow: Color(hex: "#3B82F6").opacity(0.22),
                ambientBottomGlow: Color(hex: "#1D4ED8").opacity(0.14),
                shadowColor: Color.black.opacity(0.50),
                textPrimary: Color.white,
                textSecondary: Color(hex: "#CBD5E1"),
                textTertiary: Color(hex: "#64748B"),
                chartSeries: [Color(hex: "#60A5FA"), Color(hex: "#4F7CFF"), Color(hex: "#818CF8"), Color(hex: "#FBBF24")],
                glassMaterialOpacity: 0.80
            )
        case (.cyberpunk, _):
            return AuroraThemePalette(
                kind: .cyberpunk,
                isDark: true,
                surfaceBase: Color(hex: "#0B0B14"),
                surfaceElevated: Color(hex: "#151326"),
                surfaceSubtle: Color(hex: "#1F1A36"),
                accentPrimary: Color(hex: "#A855F7"),
                accentSecondary: Color(hex: "#EC4899"),
                cyanHighlight: Color(hex: "#22D3EE"),
                warmAccent: Color(hex: "#F59E0B"),
                borderSubtle: Color(hex: "#22D3EE").opacity(0.15),
                borderRim: Color(hex: "#A855F7").opacity(0.32),
                ambientTopGlow: Color(hex: "#22D3EE").opacity(0.20),
                ambientBottomGlow: Color(hex: "#EC4899").opacity(0.16),
                shadowColor: Color.black.opacity(0.54),
                textPrimary: Color.white,
                textSecondary: Color(hex: "#E2E8F0").opacity(0.78),
                textTertiary: Color(hex: "#94A3B8"),
                chartSeries: [Color(hex: "#22D3EE"), Color(hex: "#A855F7"), Color(hex: "#EC4899"), Color(hex: "#F59E0B")],
                glassMaterialOpacity: 0.84
            )
        case (.minimalGlass, let dark):
            return AuroraThemePalette(
                kind: .minimalGlass,
                isDark: dark,
                surfaceBase: dark ? Color(hex: "#14161B").opacity(0.55) : Color.white.opacity(0.45),
                surfaceElevated: dark ? Color.white.opacity(0.08) : Color.white.opacity(0.62),
                surfaceSubtle: dark ? Color.white.opacity(0.05) : Color.black.opacity(0.05),
                accentPrimary: Color(hex: "#60A5FA"),
                accentSecondary: Color(hex: "#94A3B8"),
                cyanHighlight: Color(hex: "#38BDF8"),
                warmAccent: Color(hex: "#F59E0B"),
                borderSubtle: dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                borderRim: Color.white.opacity(dark ? 0.32 : 0.82),
                ambientTopGlow: Color.white.opacity(0.08),
                ambientBottomGlow: Color(hex: "#60A5FA").opacity(0.06),
                shadowColor: Color.black.opacity(0.24),
                textPrimary: dark ? .white : Color(hex: "#0F172A"),
                textSecondary: dark ? Color.white.opacity(0.72) : Color(hex: "#334155"),
                textTertiary: dark ? Color.white.opacity(0.42) : Color(hex: "#64748B"),
                chartSeries: [Color(hex: "#60A5FA"), Color(hex: "#38BDF8"), Color(hex: "#94A3B8"), Color(hex: "#F59E0B")],
                glassMaterialOpacity: 0.92
            )
        case (.arcticBlue, let dark):
            return AuroraThemePalette(
                kind: .arcticBlue,
                isDark: dark,
                surfaceBase: dark ? Color(hex: "#0A1520") : Color(hex: "#E6F2FA"),
                surfaceElevated: dark ? Color(hex: "#112233") : Color.white.opacity(0.84),
                surfaceSubtle: dark ? Color(hex: "#172E42") : Color(hex: "#D4E8F7"),
                accentPrimary: Color(hex: "#38BDF8"),
                accentSecondary: Color(hex: "#0EA5E9"),
                cyanHighlight: Color(hex: "#67E8F9"),
                warmAccent: Color(hex: "#FB923C"),
                borderSubtle: Color(hex: "#7DD3FC").opacity(dark ? 0.16 : 0.35),
                borderRim: Color(hex: "#BAE6FD").opacity(dark ? 0.30 : 0.78),
                ambientTopGlow: Color(hex: "#38BDF8").opacity(0.22),
                ambientBottomGlow: Color(hex: "#0284C7").opacity(0.14),
                shadowColor: Color.black.opacity(dark ? 0.42 : 0.14),
                textPrimary: dark ? .white : Color(hex: "#0C1E2E"),
                textSecondary: dark ? Color(hex: "#BAE6FD").opacity(0.80) : Color(hex: "#1E4562"),
                textTertiary: dark ? Color(hex: "#7DD3FC").opacity(0.50) : Color(hex: "#4B7391"),
                chartSeries: [Color(hex: "#67E8F9"), Color(hex: "#38BDF8"), Color(hex: "#0EA5E9"), Color(hex: "#FB923C")],
                glassMaterialOpacity: 0.76
            )
        case (.deepSpace, _):
            return AuroraThemePalette(
                kind: .deepSpace,
                isDark: true,
                surfaceBase: Color(hex: "#070712"),
                surfaceElevated: Color(hex: "#101024"),
                surfaceSubtle: Color(hex: "#191936"),
                accentPrimary: Color(hex: "#818CF8"),
                accentSecondary: Color(hex: "#A855F7"),
                cyanHighlight: Color(hex: "#2DD4BF"),
                warmAccent: Color(hex: "#FBBF24"),
                borderSubtle: Color(hex: "#A5B4FC").opacity(0.12),
                borderRim: Color(hex: "#C4B5FD").opacity(0.26),
                ambientTopGlow: Color(hex: "#6366F1").opacity(0.22),
                ambientBottomGlow: Color(hex: "#7E22CE").opacity(0.18),
                shadowColor: Color.black.opacity(0.56),
                textPrimary: Color.white,
                textSecondary: Color(hex: "#CBD5E1"),
                textTertiary: Color(hex: "#64748B"),
                chartSeries: [Color(hex: "#2DD4BF"), Color(hex: "#818CF8"), Color(hex: "#A855F7"), Color(hex: "#FBBF24")],
                glassMaterialOpacity: 0.85
            )
        case (.obsidian, _):
            return AuroraThemePalette(
                kind: .obsidian,
                isDark: true,
                surfaceBase: Color(hex: "#090A0D"),
                surfaceElevated: Color(hex: "#13151B"),
                surfaceSubtle: Color(hex: "#1C1F28"),
                accentPrimary: Color(hex: "#E2E8F0"),
                accentSecondary: Color(hex: "#38BDF8"),
                cyanHighlight: Color(hex: "#38BDF8"),
                warmAccent: Color(hex: "#F59E0B"),
                borderSubtle: Color.white.opacity(0.08),
                borderRim: Color.white.opacity(0.20),
                ambientTopGlow: Color.white.opacity(0.07),
                ambientBottomGlow: Color(hex: "#38BDF8").opacity(0.08),
                shadowColor: Color.black.opacity(0.58),
                textPrimary: Color.white,
                textSecondary: Color.white.opacity(0.68),
                textTertiary: Color.white.opacity(0.40),
                chartSeries: [Color(hex: "#E2E8F0"), Color(hex: "#38BDF8"), Color(hex: "#94A3B8"), Color(hex: "#F59E0B")],
                glassMaterialOpacity: 0.88
            )
        case (.sunset, _):
            return AuroraThemePalette(
                kind: .sunset,
                isDark: true,
                surfaceBase: Color(hex: "#140D12"),
                surfaceElevated: Color(hex: "#1F141C"),
                surfaceSubtle: Color(hex: "#2C1C28"),
                accentPrimary: Color(hex: "#FB923C"),
                accentSecondary: Color(hex: "#F43F5E"),
                cyanHighlight: Color(hex: "#FBBF24"),
                warmAccent: Color(hex: "#F59E0B"),
                borderSubtle: Color(hex: "#FDBA74").opacity(0.13),
                borderRim: Color(hex: "#FDBA74").opacity(0.26),
                ambientTopGlow: Color(hex: "#FB923C").opacity(0.22),
                ambientBottomGlow: Color(hex: "#E11D48").opacity(0.15),
                shadowColor: Color.black.opacity(0.48),
                textPrimary: Color.white,
                textSecondary: Color(hex: "#FDE6D8").opacity(0.76),
                textTertiary: Color(hex: "#FCA5A5").opacity(0.46),
                chartSeries: [Color(hex: "#FBBF24"), Color(hex: "#FB923C"), Color(hex: "#F43F5E"), Color(hex: "#A855F7")],
                glassMaterialOpacity: 0.80
            )
        case (.monochrome, let dark):
            return AuroraThemePalette(
                kind: .monochrome,
                isDark: dark,
                surfaceBase: dark ? Color(hex: "#0D0D0E") : Color(hex: "#F2F2F4"),
                surfaceElevated: dark ? Color(hex: "#18181A") : Color.white,
                surfaceSubtle: dark ? Color(hex: "#242427") : Color(hex: "#E4E4E7"),
                accentPrimary: dark ? Color(hex: "#F4F4F5") : Color(hex: "#18181B"),
                accentSecondary: Color(hex: "#A1A1AA"),
                cyanHighlight: dark ? Color(hex: "#D4D4D8") : Color(hex: "#52525B"),
                warmAccent: Color(hex: "#71717A"),
                borderSubtle: (dark ? Color.white : Color.black).opacity(0.10),
                borderRim: (dark ? Color.white : Color.black).opacity(0.24),
                ambientTopGlow: (dark ? Color.white : Color.black).opacity(0.06),
                ambientBottomGlow: Color.clear,
                shadowColor: Color.black.opacity(dark ? 0.50 : 0.14),
                textPrimary: dark ? .white : Color(hex: "#09090B"),
                textSecondary: dark ? Color(hex: "#A1A1AA") : Color(hex: "#3F3F46"),
                textTertiary: dark ? Color(hex: "#71717A") : Color(hex: "#71717A"),
                chartSeries: dark
                    ? [Color.white, Color(hex: "#D4D4D8"), Color(hex: "#A1A1AA"), Color(hex: "#71717A")]
                    : [Color(hex: "#18181B"), Color(hex: "#3F3F46"), Color(hex: "#71717A"), Color(hex: "#A1A1AA")],
                glassMaterialOpacity: 0.84
            )
        case (.custom, _):
            return customConfig.palette(isDark: isDark)
        }
    }
}

enum AuroraGraphStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case smooth = "smooth"
    case stepped = "stepped"
    case luminous = "luminous"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .smooth: return "Smooth Gradient"
        case .stepped: return "Precision Grid"
        case .luminous: return "Luminous Glow"
        }
    }
}

struct AuroraCustomThemeConfig: Codable, Equatable, Sendable {
    var name: String
    var surfaceHex: String
    var elevatedSurfaceHex: String
    var accentHex: String
    var secondaryAccentHex: String
    var cyanHex: String
    var warmHex: String
    var borderOpacity: Double
    var ambientGlowStrength: Double
    var graphStyle: AuroraGraphStyle

    init(
        name: String = "My Aurora Theme",
        surfaceHex: String = "#0E121B",
        elevatedSurfaceHex: String = "#171D2B",
        accentHex: String = "#5E8BFF",
        secondaryAccentHex: String = "#8B5CF6",
        cyanHex: String = "#38BDF8",
        warmHex: String = "#F59E0B",
        borderOpacity: Double = 0.18,
        ambientGlowStrength: Double = 0.75,
        graphStyle: AuroraGraphStyle = .smooth
    ) {
        self.name = name
        self.surfaceHex = surfaceHex
        self.elevatedSurfaceHex = elevatedSurfaceHex
        self.accentHex = accentHex
        self.secondaryAccentHex = secondaryAccentHex
        self.cyanHex = cyanHex
        self.warmHex = warmHex
        self.borderOpacity = borderOpacity
        self.ambientGlowStrength = ambientGlowStrength
        self.graphStyle = graphStyle
    }

    func palette(isDark: Bool = true) -> AuroraThemePalette {
        let base = Color(hex: surfaceHex)
        let elevated = Color(hex: elevatedSurfaceHex)
        let accent = Color(hex: accentHex)
        let secondary = Color(hex: secondaryAccentHex)
        let cyan = Color(hex: cyanHex)
        let warm = Color(hex: warmHex)
        let glow = min(1.0, max(0.0, ambientGlowStrength))
        let rim = min(0.6, max(0.04, borderOpacity))

        return AuroraThemePalette(
            kind: .custom,
            isDark: isDark,
            surfaceBase: isDark ? base : Color(hex: "#F1F5F9"),
            surfaceElevated: isDark ? elevated : Color.white.opacity(0.86),
            surfaceSubtle: isDark ? elevated.opacity(0.82) : Color(hex: "#E2E8F0"),
            accentPrimary: accent,
            accentSecondary: secondary,
            cyanHighlight: cyan,
            warmAccent: warm,
            borderSubtle: Color.white.opacity(rim * 0.65),
            borderRim: accent.opacity(rim * 1.4),
            ambientTopGlow: accent.opacity(0.24 * glow),
            ambientBottomGlow: secondary.opacity(0.18 * glow),
            shadowColor: Color.black.opacity(isDark ? 0.48 : 0.16),
            textPrimary: isDark ? .white : Color(hex: "#0F172A"),
            textSecondary: isDark ? Color.white.opacity(0.72) : Color(hex: "#334155"),
            textTertiary: isDark ? Color.white.opacity(0.42) : Color(hex: "#64748B"),
            chartSeries: [cyan, accent, secondary, warm],
            glassMaterialOpacity: 0.78
        )
    }
}

struct SavedCustomAuroraTheme: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var config: AuroraCustomThemeConfig
    var createdAt: Date

    init(id: UUID = UUID(), config: AuroraCustomThemeConfig, createdAt: Date = Date()) {
        self.id = id
        self.config = config
        self.createdAt = createdAt
    }
}

struct AuroraThemePalette: Equatable, Sendable {
    let kind: AuroraThemeKind
    let isDark: Bool
    let surfaceBase: Color
    let surfaceElevated: Color
    let surfaceSubtle: Color
    let accentPrimary: Color
    let accentSecondary: Color
    let cyanHighlight: Color
    let warmAccent: Color
    let borderSubtle: Color
    let borderRim: Color
    let ambientTopGlow: Color
    let ambientBottomGlow: Color
    let shadowColor: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let chartSeries: [Color]
    let glassMaterialOpacity: Double

    func resolvedAccent(overrideHex: String?) -> Color {
        guard let overrideHex, !overrideHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return accentPrimary
        }
        return Color(hex: overrideHex)
    }
}

enum WidgetBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case auroraGlass = "aurora_glass"
    case deepGraphite = "deep_graphite"
    case liquidFrost = "liquid_frost"
    case minimalClear = "minimal_clear"
    case solidNoir = "solid_noir"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .auroraGlass: return "Aurora Glass"
        case .deepGraphite: return "Deep Graphite"
        case .liquidFrost: return "Liquid Frost"
        case .minimalClear: return "Minimal Clear"
        case .solidNoir: return "Solid Noir"
        }
    }
}

// MARK: - Environment Support

private struct AuroraPaletteEnvironmentKey: EnvironmentKey {
    static let defaultValue: AuroraThemePalette = AuroraThemeKind.aurora.palette(isDark: true)
}

extension EnvironmentValues {
    var auroraPalette: AuroraThemePalette {
        get { self[AuroraPaletteEnvironmentKey.self] }
        set { self[AuroraPaletteEnvironmentKey.self] = newValue }
    }
}

// MARK: - Aurora Theme Manager

@MainActor
final class AuroraThemeManager: ObservableObject {
    @Published private(set) var currentPalette: AuroraThemePalette
    @Published private(set) var isSystemDarkAppearance: Bool

    private let settingsStore: SettingsStore
    private var appearanceObserver: NSKeyValueObservation?

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        let dark = Self.detectSystemDarkAppearance()
        self.isSystemDarkAppearance = dark
        let settings = settingsStore.settings
        let effectiveDark = settings.isAuroraAutoAdaptAppearance ? dark : true
        self.currentPalette = settings.activeAuroraThemeKind.palette(
            isDark: effectiveDark,
            customConfig: settings.activeAuroraCustomTheme
        )
        observeSystemAppearance()
    }

    deinit {
        appearanceObserver?.invalidate()
    }

    func refreshPalette() {
        let dark = Self.detectSystemDarkAppearance()
        isSystemDarkAppearance = dark
        let settings = settingsStore.settings
        let effectiveDark = settings.isAuroraAutoAdaptAppearance ? dark : true
        currentPalette = settings.activeAuroraThemeKind.palette(
            isDark: effectiveDark,
            customConfig: settings.activeAuroraCustomTheme
        )
    }

    func selectTheme(_ kind: AuroraThemeKind) {
        settingsStore.settings.auroraThemeKind = kind
        refreshPalette()
    }

    func setAutoAdapt(_ enabled: Bool) {
        settingsStore.settings.auroraAutoAdaptAppearance = enabled
        refreshPalette()
    }

    func updateCustomTheme(_ config: AuroraCustomThemeConfig) {
        settingsStore.settings.auroraCustomTheme = config
        if settingsStore.settings.activeAuroraThemeKind != .custom {
            settingsStore.settings.auroraThemeKind = .custom
        }
        refreshPalette()
    }

    func saveCurrentCustomPreset(name: String? = nil) {
        var config = settingsStore.settings.activeAuroraCustomTheme
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            config.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var saved = settingsStore.settings.savedAuroraCustomThemes ?? []
        saved.insert(SavedCustomAuroraTheme(config: config), at: 0)
        settingsStore.settings.savedAuroraCustomThemes = Array(saved.prefix(12))
    }

    func applySavedCustomPreset(_ preset: SavedCustomAuroraTheme) {
        settingsStore.settings.auroraCustomTheme = preset.config
        settingsStore.settings.auroraThemeKind = .custom
        refreshPalette()
    }

    func deleteSavedCustomPreset(id: UUID) {
        var saved = settingsStore.settings.savedAuroraCustomThemes ?? []
        saved.removeAll { $0.id == id }
        settingsStore.settings.savedAuroraCustomThemes = saved
    }

    private func observeSystemAppearance() {
        appearanceObserver = NSApp?.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshPalette()
            }
        }
    }

    private static func detectSystemDarkAppearance() -> Bool {
        let best = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return best != .aqua
    }
}

// MARK: - Aurora Reusable Visual Primitives

struct AuroraWidgetSurface: View {
    @Environment(\.auroraPalette) private var palette
    var cornerRadius: CGFloat = MacPilotDesign.widgetCornerRadius
    var accent: Color? = nil
    var backgroundStyle: WidgetBackgroundStyle = .auroraGlass
    var opacityLevel: Double = 1.0
    var borderOpacity: Double = 1.0
    var shadowIntensity: Double = 1.0
    var showAmbientGlow: Bool = true
    var isHovered: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let resolvedAccent = accent ?? palette.accentPrimary
        let clampedOpacity = min(1.0, max(0.2, opacityLevel))

        ZStack {
            if backgroundStyle != .solidNoir {
                VisualEffectView(
                    material: backgroundStyle == .liquidFrost ? .sidebar : .hudWindow,
                    blendingMode: .behindWindow
                )
                .opacity(backgroundStyle == .minimalClear ? 0.52 * clampedOpacity : palette.glassMaterialOpacity * clampedOpacity)
            }

            shape.fill(surfaceGradient(resolvedAccent: resolvedAccent))
                .opacity(clampedOpacity)

            if showAmbientGlow && backgroundStyle != .minimalClear {
                ZStack {
                    Circle()
                        .fill(resolvedAccent.opacity(isHovered ? 0.24 : 0.16))
                        .frame(width: 190, height: 190)
                        .blur(radius: 56)
                        .offset(x: 78, y: -96)

                    Circle()
                        .fill(palette.accentSecondary.opacity(isHovered ? 0.16 : 0.10))
                        .frame(width: 160, height: 160)
                        .blur(radius: 52)
                        .offset(x: -76, y: 92)
                }
                .allowsHitTesting(false)
            }

            // Specular edge bevel
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        palette.borderRim.opacity((isHovered ? 1.25 : 0.95) * borderOpacity),
                        resolvedAccent.opacity((isHovered ? 0.34 : 0.18) * borderOpacity),
                        palette.borderSubtle.opacity(0.8 * borderOpacity)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isHovered ? 1.15 : 1.0
            )
        }
        .clipShape(shape)
        .shadow(
            color: palette.shadowColor.opacity(min(1.0, max(0.0, shadowIntensity))),
            radius: isHovered ? 22 : 16,
            y: isHovered ? 10 : 7
        )
    }

    private func surfaceGradient(resolvedAccent: Color) -> LinearGradient {
        switch backgroundStyle {
        case .auroraGlass:
            return LinearGradient(
                colors: [
                    palette.surfaceBase.opacity(0.84),
                    palette.surfaceElevated.opacity(0.76),
                    resolvedAccent.opacity(0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .deepGraphite:
            return LinearGradient(
                colors: [
                    palette.surfaceBase.opacity(0.95),
                    palette.surfaceElevated.opacity(0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .liquidFrost:
            return LinearGradient(
                colors: [
                    Color.white.opacity(palette.isDark ? 0.11 : 0.65),
                    palette.surfaceElevated.opacity(0.54),
                    resolvedAccent.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .minimalClear:
            return LinearGradient(
                colors: [
                    palette.surfaceBase.opacity(0.32),
                    palette.surfaceElevated.opacity(0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .solidNoir:
            return LinearGradient(
                colors: [palette.surfaceBase, palette.surfaceElevated],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

struct AuroraWidgetHeader<Trailing: View>: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var accent: Color? = nil
    var livePulse: Bool = false
    @ViewBuilder var trailing: () -> Trailing

    init(
        symbol: String,
        title: String,
        subtitle: String? = nil,
        accent: Color? = nil,
        livePulse: Bool = false,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.accent = accent
        self.livePulse = livePulse
        self.trailing = trailing
    }

    var body: some View {
        let color = accent ?? palette.accentPrimary
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.24), color.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(color.opacity(0.32), lineWidth: 0.75)
                    }
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if livePulse {
                        Circle()
                            .fill(palette.cyanHighlight)
                            .frame(width: 5, height: 5)
                            .shadow(color: palette.cyanHighlight.opacity(0.8), radius: 3)
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)
            trailing()
        }
    }
}

struct AuroraMetricTile: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let label: String
    let value: String
    var detail: String? = nil
    var tint: Color? = nil

    var body: some View {
        let color = tint ?? palette.accentPrimary
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 22, height: 22)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(palette.borderSubtle, lineWidth: 0.75)
        }
    }
}

struct AuroraBadgePill: View {
    @Environment(\.auroraPalette) private var palette
    let text: String
    var symbol: String? = nil
    var tint: Color? = nil

    var body: some View {
        let color = tint ?? palette.cyanHighlight
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
            }
            Text(text)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .tracking(0.35)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.14), in: Capsule())
        .overlay {
            Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.6)
        }
    }
}

struct AuroraRingGauge: View {
    @Environment(\.auroraPalette) private var palette
    let progress: Double
    let valueText: String
    let label: String
    var symbol: String? = nil
    var tint: Color? = nil
    var secondaryTint: Color? = nil
    var lineWidth: CGFloat = 6.5

    var body: some View {
        let primary = tint ?? palette.accentPrimary
        let secondary = secondaryTint ?? palette.cyanHighlight
        let clamped = min(1.0, max(0.0, progress))

        ZStack {
            Circle()
                .stroke(palette.surfaceSubtle, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(
                        colors: [primary, secondary, primary],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: primary.opacity(0.38), radius: 5)
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: clamped)

            VStack(spacing: 1) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(primary)
                }
                Text(valueText)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                Text(label.uppercased())
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}

struct AuroraLineChart: View {
    @Environment(\.auroraPalette) private var palette
    let values: [Double]
    var color: Color? = nil
    var fillGradient: Bool = true
    var showMinMaxDots: Bool = false
    var baselineNormalized: Double? = nil

    var body: some View {
        GeometryReader { proxy in
            let w = max(1, proxy.size.width)
            let h = max(1, proxy.size.height)
            let strokeColor = color ?? palette.cyanHighlight

            if values.count < 2 {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h * 0.55))
                    path.addLine(to: CGPoint(x: w, y: h * 0.55))
                }
                .stroke(strokeColor.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            } else {
                let rawMin = values.min() ?? 0
                let rawMax = values.max() ?? 1
                let span = max(0.0001, rawMax - rawMin)
                let points: [CGPoint] = values.enumerated().map { idx, val in
                    let x = w * CGFloat(idx) / CGFloat(values.count - 1)
                    let norm = (val - rawMin) / span
                    let y = h - (CGFloat(norm) * (h - 8)) - 4
                    return CGPoint(x: x, y: y)
                }

                ZStack {
                    if let baseline = baselineNormalized {
                        let baseY = h - (CGFloat(min(1, max(0, baseline))) * (h - 8)) - 4
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: baseY))
                            p.addLine(to: CGPoint(x: w, y: baseY))
                        }
                        .stroke(palette.textTertiary.opacity(0.4), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                    }

                    if fillGradient {
                        areaPath(points: points, height: h)
                            .fill(
                                LinearGradient(
                                    colors: [strokeColor.opacity(0.34), strokeColor.opacity(0.03)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }

                    smoothLinePath(points: points)
                        .stroke(
                            LinearGradient(
                                colors: [strokeColor.opacity(0.82), strokeColor, palette.accentSecondary.opacity(0.9)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                        )
                        .shadow(color: strokeColor.opacity(0.35), radius: 4, y: 2)

                    if showMinMaxDots, let last = points.last {
                        Circle()
                            .fill(strokeColor)
                            .frame(width: 6, height: 6)
                            .overlay { Circle().stroke(.white, lineWidth: 1.2) }
                            .position(last)
                            .shadow(color: strokeColor.opacity(0.75), radius: 4)
                    }
                }
            }
        }
    }

    private func smoothLinePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let mid = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
            path.addQuadCurve(to: mid, control: p0)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    private func areaPath(points: [CGPoint], height: CGFloat) -> Path {
        var path = smoothLinePath(points: points)
        if let last = points.last, let first = points.first {
            path.addLine(to: CGPoint(x: last.x, y: height))
            path.addLine(to: CGPoint(x: first.x, y: height))
            path.closeSubpath()
        }
        return path
    }
}

struct AuroraBarChart: View {
    @Environment(\.auroraPalette) private var palette
    let values: [Double]
    var color: Color? = nil
    var highlightLast: Bool = true

    var body: some View {
        let maxVal = max(0.001, values.max() ?? 1)
        let tint = color ?? palette.accentPrimary

        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                let fraction = min(1, max(0.08, value / maxVal))
                let isLast = highlightLast && index == values.count - 1
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isLast
                                ? [palette.cyanHighlight, tint]
                                : [tint.opacity(0.65), tint.opacity(0.28)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .scaleEffect(x: 1, y: fraction, anchor: .bottom)
            }
        }
    }
}

struct AuroraShimmerLoadingView: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(palette.accentPrimary.opacity(0.14))
                    .frame(width: 58, height: 58)
                    .overlay {
                        Circle().strokeBorder(palette.accentPrimary.opacity(0.32), lineWidth: 1)
                    }
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(palette.cyanHighlight)
            }
            ProgressView()
                .controlSize(.small)
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }
}

struct AuroraStatusEmptyView: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(palette.surfaceElevated)
                    .frame(width: 48, height: 48)
                    .overlay {
                        Circle().strokeBorder(palette.borderRim, lineWidth: 0.8)
                    }
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(palette.accentPrimary)
            }
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Text(message)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }
}

struct AuroraHoverLiftModifier: ViewModifier {
    private var _isHovered = State(initialValue: false)
    private var isHovered: Bool {
        get { _isHovered.wrappedValue }
        nonmutating set { _isHovered.wrappedValue = newValue }
    }
    var scale: CGFloat = 1.012

    func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered ? scale : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

extension View {
    func auroraHoverLift(_ scale: CGFloat = 1.012) -> some View {
        modifier(AuroraHoverLiftModifier(scale: scale))
    }
}
