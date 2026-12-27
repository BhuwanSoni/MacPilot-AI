import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WallpaperModal: Identifiable {
    case library
    case settings
    case preview(UUID)

    var id: String {
        switch self {
        case .library: return "library"
        case .settings: return "settings"
        case .preview(let id): return "preview-\(id.uuidString)"
        }
    }
}

struct WallpaperWidget: View {
    @EnvironmentObject private var wallpaper: WallpaperStore
    @EnvironmentObject private var appModel: AppModel

    private var _hovering = State(initialValue: false)
    private var hovering: Bool {
        get { _hovering.wrappedValue }
        nonmutating set { _hovering.wrappedValue = newValue }
    }
    private var _controlsPinned = State(initialValue: false)
    private var controlsPinned: Bool {
        get { _controlsPinned.wrappedValue }
        nonmutating set { _controlsPinned.wrappedValue = newValue }
    }
    private var _dropTargeted = State(initialValue: false)
    private var dropTargeted: Bool {
        get { _dropTargeted.wrappedValue }
        nonmutating set { _dropTargeted.wrappedValue = newValue }
    }
    private var _modal = State<WallpaperModal?>(initialValue: nil)
    private var modal: WallpaperModal? {
        get { _modal.wrappedValue }
        nonmutating set { _modal.wrappedValue = newValue }
    }
    private var modalBinding: Binding<WallpaperModal?> { _modal.projectedValue }
    private var dropBinding: Binding<Bool> { _dropTargeted.projectedValue }

    private var accent: Color { appModel.accentColor }
    private var showControls: Bool { hovering || controlsPinned || dropTargeted }

    var body: some View {
        ZStack {
            ambientBackground
            content
            if let current = wallpaper.currentImage, !wallpaper.isMissing(current), !wallpaper.images.isEmpty {
                controlsOverlay(current)
            }
            if dropTargeted {
                dropOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.28))
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.18)) { hovering = inside }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: dropBinding) { providers in
            wallpaper.handleDrop(providers: providers)
        }
        .sheet(item: modalBinding) { item in
            modalContent(item)
                .environmentObject(wallpaper)
                .environmentObject(appModel)
        }
        .contextMenu { contextMenu }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Memories photo frame")
    }

    private var ambientBackground: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.035, green: 0.075, blue: 0.09), Color(red: 0.03, green: 0.03, blue: 0.055)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [accent.opacity(0.24), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 360
            )
        }
    }

    @ViewBuilder
    private var content: some View {
        if wallpaper.images.isEmpty {
            emptyState
        } else if let current = wallpaper.currentImage {
            if wallpaper.isMissing(current) {
                missingState(current)
            } else if let image = wallpaper.loadImage(for: current) {
                photoStage(image: image, item: current)
            } else {
                missingState(current)
            }
        } else {
            emptyState
        }
    }

    private func photoStage(image: NSImage, item: WallpaperImage) -> some View {
        ZStack {
            photoContent(image)
                .id(item.id)
                .transition(photoTransition)
                .onTapGesture(count: 2) { modal = .preview(item.id) }
                .onTapGesture { controlsPinned.toggle() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .animation(transitionAnimation, value: wallpaper.currentImageID)
        .scaleEffect(hovering && !dropTargeted ? 1.012 : 1)
        .animation(.easeOut(duration: 0.28), value: hovering)
        .help("Double-click to preview. Click to pin controls.")
    }

    @ViewBuilder
    private func photoContent(_ image: NSImage) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            switch wallpaper.fitMode {
            case .fill:
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            case .fit:
                ZStack {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 26)
                        .opacity(0.58)
                        .clipped()
                    Rectangle().fill(.black.opacity(0.22))
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size.width, height: size.height)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.white.opacity(0.065))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                Image(systemName: dropTargeted ? "photo.badge.plus" : "photo.on.rectangle.angled")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .frame(width: 82, height: 104)
            .scaleEffect(dropTargeted ? 1.05 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: dropTargeted)

            VStack(spacing: 4) {
                Text("Your Memories")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Drop photos here or choose files to create a private, rotating portrait frame.")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.58))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: 230)
            }

            HStack(spacing: 8) {
                Button {
                    wallpaper.chooseImages()
                } label: {
                    Label("Add Photos", systemImage: "plus")
                }
                .buttonStyle(WallpaperProminentButtonStyle(tint: accent))
                Button("Library") { modal = .library }
                    .buttonStyle(WallpaperSubtleButtonStyle())
            }

            Text("JPG · PNG · HEIC · WEBP")
                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(.white.opacity(0.34))
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func missingState(_ item: WallpaperImage) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(.orange.opacity(0.16))
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 27, weight: .medium))
                    .foregroundStyle(.orange)
            }
            .frame(width: 66, height: 66)
            VStack(spacing: 4) {
                Text("Photo unavailable")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(item.displayName)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text("This file was moved, renamed, or is no longer accessible.")
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.48))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 218)
            }
            HStack(spacing: 7) {
                Button("Locate…") { wallpaper.chooseReplacement(for: item.id) }
                    .buttonStyle(WallpaperProminentButtonStyle(tint: accent))
                if wallpaper.images.count > 1 {
                    Button("Next") { wallpaper.next() }
                        .buttonStyle(WallpaperSubtleButtonStyle())
                }
                Button("Remove", role: .destructive) { wallpaper.remove(id: item.id) }
                    .buttonStyle(WallpaperSubtleButtonStyle())
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func controlsOverlay(_ item: WallpaperImage) -> some View {
        VStack(spacing: 0) {
            topBar(item)
            Spacer(minLength: 0)
            if showControls {
                bottomBar(item)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(11)
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: showControls)
    }

    private func topBar(_ item: WallpaperImage) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent)
                Text("MEMORIES")
                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.86))
                Text(slideshowStatusLabel)
                    .font(.system(size: 6.8, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(wallpaper.isPaused || !wallpaper.autoPlay ? .orange : accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.08)))
            }
            .padding(.horizontal, 8)
            .frame(height: 25)
            .background(WallpaperCapsuleBackground())

            Spacer(minLength: 4)

            if item.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.pink)
                    .frame(width: 25, height: 25)
                    .background(WallpaperCapsuleBackground(circular: true))
                    .accessibilityLabel("Favorite photo")
            }

            if let index = wallpaper.images.firstIndex(where: { $0.id == item.id }) {
                Text("\(index + 1) / \(wallpaper.images.count)")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.86))
                    .padding(.horizontal, 8)
                    .frame(height: 25)
                    .background(WallpaperCapsuleBackground())
                    .accessibilityLabel("Photo \(index + 1) of \(wallpaper.images.count)")
            }
        }
    }

    private func bottomBar(_ item: WallpaperImage) -> some View {
        VStack(spacing: 7) {
            if hovering || controlsPinned {
                Text(item.displayName)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 23)
                    .background(WallpaperCapsuleBackground())
                    .transition(.opacity)
            }
            HStack(spacing: 4) {
                WallpaperIconButton(symbol: "backward.end.fill", help: "Previous photo") { wallpaper.previous() }
                WallpaperIconButton(
                    symbol: wallpaper.isPaused || !wallpaper.autoPlay ? "play.fill" : "pause.fill",
                    help: slideshowToggleHelp
                ) { wallpaper.togglePause() }
                WallpaperIconButton(symbol: "forward.end.fill", help: "Next photo") { wallpaper.next() }

                Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 18).padding(.horizontal, 2)

                WallpaperIconButton(symbol: "plus", help: "Add photos") { wallpaper.chooseImages() }
                WallpaperIconButton(symbol: "photo.stack", help: "Open photo library") { modal = .library }
                WallpaperIconButton(symbol: "slider.horizontal.3", help: "Memories settings") { modal = .settings }
            }
            .padding(.horizontal, 7)
            .frame(height: 39)
            .background(WallpaperCapsuleBackground())
        }
    }

    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(Color.black.opacity(0.46))
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(accent.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 29, weight: .semibold))
                    .foregroundStyle(accent)
                Text("Drop photos to add")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .padding(18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .padding(7)
        .allowsHitTesting(false)
    }

    private var slideshowStatusLabel: String {
        if !wallpaper.autoPlay { return "MANUAL" }
        if wallpaper.isPaused { return "PAUSED" }
        if wallpaper.images.count < 2 { return "SINGLE" }
        return WallpaperIntervalPreset.formatDuration(wallpaper.intervalSeconds).uppercased()
    }

    private var slideshowToggleHelp: String {
        if !wallpaper.autoPlay { return "Automatic rotation is off in settings" }
        if wallpaper.images.count < 2 { return "Add another photo to start a slideshow" }
        return wallpaper.isPaused ? "Resume slideshow" : "Pause slideshow"
    }

    private var photoTransition: AnyTransition {
        switch wallpaper.transition {
        case .crossfade:
            return .opacity
        case .zoom:
            return .opacity.combined(with: .scale(scale: 1.045))
        case .slide:
            let forward = wallpaper.lastMotionDirection >= 0
            return .asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
            )
        }
    }

    private var transitionAnimation: Animation? {
        guard appModel.settings.settings.animationsEnabled, !appModel.settings.settings.reduceMotion else { return nil }
        switch wallpaper.transition {
        case .crossfade: return .easeInOut(duration: 0.62)
        case .zoom: return .easeInOut(duration: 0.72)
        case .slide: return .spring(response: 0.56, dampingFraction: 0.86)
        }
    }

    @ViewBuilder
    private func modalContent(_ item: WallpaperModal) -> some View {
        switch item {
        case .library:
            WallpaperLibraryView()
        case .settings:
            WallpaperSettingsView()
        case .preview(let id):
            if let image = wallpaper.images.first(where: { $0.id == id }) {
                WallpaperPreviewView(image: image)
            } else {
                EmptyStateView(symbol: "photo", title: "Photo unavailable", message: "This photo is no longer in the library.")
                    .frame(width: 560, height: 420)
            }
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if wallpaper.images.count > 1 {
            Button("Next Photo") { wallpaper.next() }
            Button("Previous Photo") { wallpaper.previous() }
            Button(wallpaper.isPaused ? "Resume Slideshow" : "Pause Slideshow") { wallpaper.togglePause() }
            Divider()
        }
        Button("Add Photos…") { wallpaper.chooseImages() }
        Button("Photo Library…") { modal = .library }
        Button("Memories Settings…") { modal = .settings }
        if let current = wallpaper.currentImage {
            Button(current.isFavorite ? "Remove Favorite" : "Favorite Photo") {
                wallpaper.toggleFavorite(id: current.id)
            }
            Button("Preview Photo") { modal = .preview(current.id) }
        }
        Divider()
        Button("Desktop Widgets") { appModel.selectedSection = .widgets }
    }
}

struct WallpaperPreviewView: View {
    @EnvironmentObject private var wallpaper: WallpaperStore
    @Environment(\.dismiss) private var dismiss
    let image: WallpaperImage

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)
            if let loaded = wallpaper.loadImage(for: image) {
                Image(nsImage: loaded)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(30)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.orange)
                    Text("This photo is not available at its saved location.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 8) {
                        Button("Locate…") { wallpaper.chooseReplacement(for: image.id) }
                            .buttonStyle(WallpaperProminentButtonStyle(tint: Color(hex: "#5E8BFF")))
                        Button("Remove") { wallpaper.remove(id: image.id); dismiss() }
                            .buttonStyle(WallpaperSubtleButtonStyle())
                    }
                }
            }

            VStack {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.displayName)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(image.addedAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close preview")
                    .accessibilityLabel("Close preview")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.5))
                Spacer()
            }
        }
        .frame(minWidth: 700, minHeight: 520)
    }
}

struct WallpaperCapsuleBackground: View {
    var circular = false

    var body: some View {
        Group {
            if circular {
                Circle().fill(.black.opacity(0.34))
                    .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
            } else {
                Capsule(style: .continuous)
                    .fill(.black.opacity(0.34))
                    .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
            }
        }
        .background(.ultraThinMaterial)
        .clipShape(circular ? AnyShape(Circle()) : AnyShape(Capsule(style: .continuous)))
    }
}

struct WallpaperIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    private var _hover = State(initialValue: false)
    private var hover: Bool {
        get { _hover.wrappedValue }
        nonmutating set { _hover.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(hover ? 1 : 0.84))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(hover ? 0.16 : 0.055)))
                .scaleEffect(hover ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct WallpaperProminentButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Capsule(style: .continuous)
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.6))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct WallpaperSubtleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(.primary.opacity(configuration.isPressed ? 0.13 : 0.07), in: Capsule(style: .continuous))
            .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.6))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
