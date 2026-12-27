import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WallpaperLibraryView: View {
    @EnvironmentObject private var wallpaper: WallpaperStore
    @Environment(\.dismiss) private var dismiss

    private var _previewImage = State<WallpaperImage?>(initialValue: nil)
    private var previewImage: WallpaperImage? {
        get { _previewImage.wrappedValue }
        nonmutating set { _previewImage.wrappedValue = newValue }
    }
    private var _dropTargeted = State(initialValue: false)
    private var dropTargeted: Bool {
        get { _dropTargeted.wrappedValue }
        nonmutating set { _dropTargeted.wrappedValue = newValue }
    }
    private var dropBinding: Binding<Bool> { _dropTargeted.projectedValue }
    private var _confirmRemoveAll = State(initialValue: false)
    private var confirmRemoveAll: Bool {
        get { _confirmRemoveAll.wrappedValue }
        nonmutating set { _confirmRemoveAll.wrappedValue = newValue }
    }
    private var confirmRemoveAllBinding: Binding<Bool> { _confirmRemoveAll.projectedValue }

    private let columns = [GridItem(.adaptive(minimum: 148, maximum: 188), spacing: 14)]

    var body: some View {
        ZStack {
            libraryBackground
            VStack(spacing: 0) {
                header
                Divider().opacity(0.25)
                libraryBody
                Divider().opacity(0.25)
                footer
            }
            if let previewImage {
                previewOverlay(previewImage)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 760, idealWidth: 820, minHeight: 600, idealHeight: 680)
        .onDrop(of: [UTType.fileURL], isTargeted: dropBinding) { providers in
            wallpaper.handleDrop(providers: providers)
        }
        .confirmationDialog("Remove every photo from Memories?", isPresented: confirmRemoveAllBinding, titleVisibility: .visible) {
            Button("Remove All Photos", role: .destructive) { wallpaper.removeAll() }
        } message: {
            Text("Only MacPilot's references are removed. Your original image files are not deleted.")
        }
    }

    private var libraryBackground: some View {
        ZStack {
            VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
            LinearGradient(
                colors: [Color(red: 0.03, green: 0.07, blue: 0.085).opacity(0.82), Color.black.opacity(0.28)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: "#5E8BFF").opacity(0.18))
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: "#7BA4FF"))
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("Memories Library")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(librarySummary)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.white.opacity(0.52))
            }
            Spacer()
            if wallpaper.missingImageCount > 0 {
                Button("Remove Missing (\(wallpaper.missingImageCount))") { wallpaper.removeMissing() }
                    .buttonStyle(WallpaperSubtleButtonStyle())
            }
            Button {
                wallpaper.chooseImages()
            } label: {
                Label("Add Photos", systemImage: "plus")
            }
            .buttonStyle(WallpaperProminentButtonStyle(tint: Color(hex: "#5E8BFF")))
            Button("Done") { dismiss() }
                .buttonStyle(WallpaperSubtleButtonStyle())
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    private var librarySummary: String {
        if wallpaper.images.isEmpty { return "No photos yet" }
        let favorites = wallpaper.images.filter(\.isFavorite).count
        let base = "\(wallpaper.images.count) \(wallpaper.images.count == 1 ? "photo" : "photos")"
        return favorites > 0 ? "\(base) · \(favorites) favorite\(favorites == 1 ? "" : "s")" : base
    }

    @ViewBuilder
    private var libraryBody: some View {
        if wallpaper.images.isEmpty {
            emptyLibrary
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = wallpaper.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(error).font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                            Spacer()
                            Button("Dismiss") { wallpaper.clearError() }.buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(10)
                        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Array(wallpaper.images.enumerated()), id: \.element.id) { index, image in
                            photoCard(image, index: index)
                        }
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.white.opacity(0.055))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(dropTargeted ? Color(hex: "#7BA4FF") : .white.opacity(0.16), style: StrokeStyle(lineWidth: 1.2, dash: [7, 6]))
                Image(systemName: dropTargeted ? "photo.badge.plus" : "photos")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.88))
            }
            .frame(width: 98, height: 124)
            .scaleEffect(dropTargeted ? 1.05 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.78), value: dropTargeted)
            Text(dropTargeted ? "Drop to add these photos" : "Build your private photo frame")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Add photos from your Mac or drag image files here. MacPilot stores references and metadata rather than duplicating your originals.")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 340)
            Button {
                wallpaper.chooseImages()
            } label: {
                Label("Choose Photos", systemImage: "plus")
            }
            .buttonStyle(WallpaperProminentButtonStyle(tint: Color(hex: "#5E8BFF")))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .background(dropTargeted ? Color(hex: "#5E8BFF").opacity(0.07) : Color.clear)
    }

    private func photoCard(_ image: WallpaperImage, index: Int) -> some View {
        let missing = wallpaper.isMissing(image)
        let current = wallpaper.currentImage?.id == image.id
        let thumbnail = missing ? nil : wallpaper.thumbnail(for: image, maxPixelSize: 440)

        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(
                        colors: [.orange.opacity(0.16), .secondary.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    VStack(spacing: 7) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 25, weight: .light))
                            .foregroundStyle(.orange)
                        Text("File unavailable")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                        Button("Locate…") { wallpaper.chooseReplacement(for: image.id) }
                            .buttonStyle(WallpaperSubtleButtonStyle())
                    }
                }

                VStack {
                    HStack {
                        if image.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.pink)
                                .frame(width: 24, height: 24)
                                .background(WallpaperCapsuleBackground(circular: true))
                        }
                        Spacer()
                        if missing {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.orange)
                                .frame(width: 24, height: 24)
                                .background(WallpaperCapsuleBackground(circular: true))
                        }
                    }
                    Spacer()
                    if current && !missing {
                        HStack(spacing: 4) {
                            Circle().fill(Color.green).frame(width: 5, height: 5)
                            Text("NOW SHOWING")
                                .font(.system(size: 7, weight: .heavy, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(WallpaperCapsuleBackground())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
            }
            .frame(height: 174)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(current ? Color(hex: "#7BA4FF").opacity(0.8) : .white.opacity(0.1), lineWidth: current ? 1.4 : 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture { previewImage = image }

            VStack(alignment: .leading, spacing: 1) {
                Text(image.displayName)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                Text("Photo \(index + 1) · \(image.addedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.system(size: 8.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                LibraryMiniButton(
                    symbol: missing ? "folder.badge.questionmark" : "play.rectangle.fill",
                    help: missing ? "Locate this photo" : "Show this photo now",
                    tint: current ? Color(hex: "#7BA4FF") : nil
                ) {
                    if missing { wallpaper.chooseReplacement(for: image.id) } else { wallpaper.select(id: image.id) }
                }
                LibraryMiniButton(symbol: "chevron.up", help: "Move earlier in slideshow") {
                    wallpaper.move(id: image.id, direction: -1)
                }
                LibraryMiniButton(symbol: "chevron.down", help: "Move later in slideshow") {
                    wallpaper.move(id: image.id, direction: 1)
                }
                Spacer(minLength: 0)
                LibraryMiniButton(
                    symbol: image.isFavorite ? "heart.fill" : "heart",
                    help: image.isFavorite ? "Remove favorite" : "Favorite photo",
                    tint: image.isFavorite ? .pink : nil
                ) { wallpaper.toggleFavorite(id: image.id) }
                LibraryMiniButton(symbol: "trash", help: "Remove from Memories", tint: .red.opacity(0.85)) {
                    if current { wallpaper.remove(id: image.id) } else { wallpaper.remove(id: image.id) }
                }
            }
        }
        .padding(9)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.7))
        .contextMenu {
            Button("Preview") { previewImage = image }
            if missing {
                Button("Locate…") { wallpaper.chooseReplacement(for: image.id) }
            } else {
                Button("Show Now") { wallpaper.select(id: image.id) }
            }
            Button(image.isFavorite ? "Remove Favorite" : "Favorite") { wallpaper.toggleFavorite(id: image.id) }
            Divider()
            Button("Move Earlier") { wallpaper.move(id: image.id, direction: -1) }
            Button("Move Later") { wallpaper.move(id: image.id, direction: 1) }
            Divider()
            Button("Remove from Memories", role: .destructive) { wallpaper.remove(id: image.id) }
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.shield")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            Text("Photos stay in their original folders. MacPilot saves local references, order, and slideshow settings only.")
                .font(.system(size: 9, design: .rounded))
                .foregroundStyle(.white.opacity(0.46))
            Spacer()
            if !wallpaper.images.isEmpty {
                Button("Remove All…", role: .destructive) { confirmRemoveAll = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.red.opacity(0.8))
            }
            Text("\(wallpaper.images.count) total")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    private func previewOverlay(_ image: WallpaperImage) -> some View {
        ZStack {
            Color.black.opacity(0.78)
                .onTapGesture { previewImage = nil }
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.displayName)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Added \(image.addedAt.formatted(date: .long, time: .omitted))")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    Button { previewImage = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close preview")
                }

                if wallpaper.isMissing(image) {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(.orange)
                        Text("This photo file was moved or is no longer accessible.")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                        Button("Locate Photo…") { wallpaper.chooseReplacement(for: image.id) }
                            .buttonStyle(WallpaperProminentButtonStyle(tint: Color(hex: "#5E8BFF")))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let loaded = wallpaper.loadImage(for: image) {
                    Image(nsImage: loaded)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Text("Unable to render this image.")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack(spacing: 8) {
                    Button {
                        wallpaper.toggleFavorite(id: image.id)
                        previewImage = wallpaper.images.first(where: { $0.id == image.id })
                    } label: {
                        Label(image.isFavorite ? "Favorited" : "Favorite", systemImage: image.isFavorite ? "heart.fill" : "heart")
                    }
                    .buttonStyle(WallpaperSubtleButtonStyle())
                    if !wallpaper.isMissing(image) {
                        Button {
                            wallpaper.select(id: image.id)
                            previewImage = nil
                        } label: {
                            Label("Show in Frame", systemImage: "play.rectangle.fill")
                        }
                        .buttonStyle(WallpaperProminentButtonStyle(tint: Color(hex: "#5E8BFF")))
                    }
                    Spacer()
                    Button("Remove", role: .destructive) {
                        wallpaper.remove(id: image.id)
                        previewImage = nil
                    }
                    .buttonStyle(WallpaperSubtleButtonStyle())
                }
            }
            .padding(20)
            .frame(maxWidth: 740, maxHeight: 610)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
            .padding(28)
        }
    }
}

private struct LibraryMiniButton: View {
    let symbol: String
    let help: String
    var tint: Color? = nil
    let action: () -> Void
    private var _hover = State(initialValue: false)
    private var hover: Bool {
        get { _hover.wrappedValue }
        nonmutating set { _hover.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(tint ?? Color.white.opacity(hover ? 0.95 : 0.68))
                .frame(width: 25, height: 24)
                .background(.white.opacity(hover ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
    }
}

struct WallpaperSettingsView: View {
    @EnvironmentObject private var wallpaper: WallpaperStore
    @Environment(\.dismiss) private var dismiss

    private var _showLibrary = State(initialValue: false)
    private var showLibrary: Bool {
        get { _showLibrary.wrappedValue }
        nonmutating set { _showLibrary.wrappedValue = newValue }
    }
    private var showLibraryBinding: Binding<Bool> { _showLibrary.projectedValue }
    private var _confirmReset = State(initialValue: false)
    private var confirmReset: Bool {
        get { _confirmReset.wrappedValue }
        nonmutating set { _confirmReset.wrappedValue = newValue }
    }
    private var confirmResetBinding: Binding<Bool> { _confirmReset.projectedValue }

    private var intervalSelectionBinding: Binding<WallpaperIntervalPreset> {
        Binding(
            get: { wallpaper.intervalPreset },
            set: { preset in
                if preset == .custom {
                    if wallpaper.intervalPreset != .custom {
                        wallpaper.intervalSeconds = 180
                    }
                } else {
                    wallpaper.intervalSeconds = TimeInterval(preset.rawValue)
                }
            }
        )
    }

    private var customIntervalBinding: Binding<Double> {
        Binding(
            get: { wallpaper.intervalSeconds },
            set: { wallpaper.intervalSeconds = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.25)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    slideshowCard
                    libraryCard
                    privacyNote
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 620, height: 600)
        .background(
            LinearGradient(
                colors: [Color(red: 0.055, green: 0.07, blue: 0.09), Color(red: 0.035, green: 0.04, blue: 0.055)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .sheet(isPresented: showLibraryBinding) {
            WallpaperLibraryView()
                .environmentObject(wallpaper)
        }
        .confirmationDialog("Reset slideshow settings?", isPresented: confirmResetBinding, titleVisibility: .visible) {
            Button("Reset Settings", role: .destructive) { wallpaper.resetSettings() }
        } message: {
            Text("Restores a 5-minute crossfade with sequential playback and Fill framing. Your photos and favorites are kept.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: "#5E8BFF").opacity(0.2))
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: "#86A9FF"))
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("Smart Wallpaper Settings")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("Shape how your memories rotate on the desktop.")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    private var slideshowCard: some View {
        SettingsCard(title: "Slideshow", symbol: "photo.on.rectangle.angled") {
            SettingsLine("Automatic rotation", subtitle: "Advance through your photo library while MacPilot is running.") {
                Toggle("Automatic rotation", isOn: $wallpaper.autoPlay)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsLine("Interval", subtitle: "Changes apply immediately and persist across restarts.") {
                Picker("Interval", selection: intervalSelectionBinding) {
                    ForEach(WallpaperIntervalPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                .labelsHidden()
                .frame(width: 205)
            }
            if wallpaper.intervalPreset == .custom {
                SettingsLine("Custom interval", subtitle: "Adjust in 15-second steps.") {
                    Stepper(value: customIntervalBinding, in: 15...86_400, step: 15) {
                        Text(WallpaperIntervalPreset.formatDuration(wallpaper.intervalSeconds))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .frame(width: 106, alignment: .leading)
                    }
                    .frame(width: 210)
                }
            }
            SettingsLine("Transition") {
                Picker("Transition", selection: $wallpaper.transition) {
                    ForEach(WallpaperTransitionStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .labelsHidden()
                .frame(width: 205)
            }
            SettingsLine("Order") {
                Picker("Order", selection: $wallpaper.order) {
                    ForEach(WallpaperPlaybackOrder.allCases) { order in
                        Text(order.label).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 205)
            }
            SettingsLine("Photo framing", subtitle: "Fit shows the whole image; Fill crops to the portrait frame without stretching.") {
                Picker("Framing", selection: $wallpaper.fitMode) {
                    ForEach(WallpaperFitMode.allCases) { mode in
                        Text(mode == .fill ? "Fill" : "Fit").tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 205)
            }
            HStack(spacing: 9) {
                Image(systemName: wallpaper.isSlideshowActive ? "play.circle.fill" : "pause.circle.fill")
                    .foregroundStyle(wallpaper.isSlideshowActive ? Color.green : Color.orange)
                Text(slideshowStateText)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                if wallpaper.images.count > 1 {
                    Button("Next Photo") { wallpaper.next() }
                        .buttonStyle(PillButtonStyle())
                }
            }
        }
    }

    private var libraryCard: some View {
        SettingsCard(title: "Photo Library", symbol: "photo.stack") {
            SettingsLine("Collection", subtitle: librarySummary) {
                Text("\(wallpaper.images.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.primary.opacity(0.07), in: Capsule())
            }
            HStack(spacing: 8) {
                Button("Manage Library") { showLibrary = true }
                    .buttonStyle(PillButtonStyle(prominent: true))
                Button("Add Photos") { wallpaper.chooseImages() }
                    .buttonStyle(PillButtonStyle())
                Spacer()
                Button("Reset Settings") { confirmReset = true }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("MacPilot references photos in their existing folders and stores only local metadata, ordering, and slideshow preferences. Missing files remain recoverable with Locate.")
                .font(.system(size: 9.5, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private var librarySummary: String {
        if wallpaper.images.isEmpty { return "No photos added yet." }
        let missing = wallpaper.missingImageCount
        let base = "\(wallpaper.images.count) \(wallpaper.images.count == 1 ? "photo" : "photos")"
        return missing > 0 ? "\(base) · \(missing) missing" : "\(base) · \(wallpaper.images.filter(\.isFavorite).count) favorites"
    }

    private var slideshowStateText: String {
        if !wallpaper.autoPlay { return "Automatic rotation off — use the widget arrows to move manually." }
        if wallpaper.isPaused { return "Slideshow paused. Resume from the widget or the Pause button." }
        if wallpaper.images.count < 2 { return "Add at least two photos to begin rotation." }
        return "Rotating \(wallpaper.order.label.lowercased()) every \(WallpaperIntervalPreset.formatDuration(wallpaper.intervalSeconds))."
    }
}
