import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. Clipboard History Widget

struct ClipboardHistoryWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _copiedID = State<UUID?>(initialValue: nil)
    private var copiedID: UUID? {
        get { _copiedID.wrappedValue }
        nonmutating set { _copiedID.wrappedValue = newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AuroraBadgePill(
                    text: desktop.isClipboardPaused ? "PAUSED" : "\(desktop.clipHistory.count) CLIPS",
                    symbol: "doc.on.clipboard",
                    tint: desktop.isClipboardPaused ? palette.warmAccent : palette.cyanHighlight
                )
                Spacer()
                Button(desktop.isClipboardPaused ? "Resume" : "Pause") {
                    desktop.isClipboardPaused.toggle()
                }
                .buttonStyle(PillButtonStyle())
                Button("Clear") {
                    desktop.clearClipHistory()
                }
                .buttonStyle(PillButtonStyle())
                .disabled(desktop.clipHistory.isEmpty)
            }

            if desktop.clipHistory.isEmpty {
                AuroraStatusEmptyView(
                    symbol: "clipboard",
                    title: "Clipboard History Empty",
                    message: "Copy text anywhere on macOS to capture recent clips locally with privacy pause control."
                )
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(desktop.clipHistory) { item in
                            Button {
                                desktop.copyClipToPasteboard(item)
                                copiedID = item.id
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.text)
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(2)
                                        Text(item.copiedAt.formatted(date: .omitted, time: .shortened))
                                            .font(.system(size: 8.5, design: .rounded))
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                    Spacer()
                                    Image(systemName: copiedID == item.id ? "checkmark.circle.fill" : "doc.on.doc")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(copiedID == item.id ? .green : palette.accentPrimary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
    }
}

// MARK: - 2. QR Code Generator Widget

struct QRGeneratorWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _savedNotice = State<String?>(initialValue: nil)
    private var savedNotice: String? {
        get { _savedNotice.wrappedValue }
        nonmutating set { _savedNotice.wrappedValue = newValue }
    }

    var body: some View {
        let image = desktop.qrImage(for: desktop.qrInputText)
        VStack(spacing: 10) {
            TextField("Enter URL or text for QR…", text: Binding(
                get: { desktop.qrInputText },
                set: { desktop.qrInputText = $0 }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11))

            if let image {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 140, height: 140)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: palette.shadowColor, radius: 8)
            } else {
                AuroraStatusEmptyView(symbol: "qrcode", title: "Type Text Above", message: "CoreImage generates crisp offline QR codes instantly.")
            }

            HStack(spacing: 8) {
                Button("Copy PNG") {
                    guard let image else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                    savedNotice = "Copied to clipboard"
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(image == nil)

                Button("Save PNG…") {
                    guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { return }
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.png]
                    panel.nameFieldStringValue = "MacPilot-QR.png"
                    if panel.runModal() == .OK, let url = panel.url {
                        try? png.write(to: url, options: .atomic)
                        savedNotice = "Saved \(url.lastPathComponent)"
                    }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(image == nil)
            }

            if let savedNotice {
                Text(savedNotice)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.cyanHighlight)
            }
        }
        .padding(14)
    }
}

// MARK: - 3. Unit Converter Widget

struct UnitConverterWidget: View {
    @Environment(\.auroraPalette) private var palette

    private var _category = State<UnitCategory>(initialValue: .length)
    private var category: UnitCategory {
        get { _category.wrappedValue }
        nonmutating set { _category.wrappedValue = newValue }
    }
    private var categoryBinding: Binding<UnitCategory> { _category.projectedValue }

    private var _inputValue = State(initialValue: "10")
    private var inputValue: String {
        get { _inputValue.wrappedValue }
        nonmutating set { _inputValue.wrappedValue = newValue }
    }
    private var inputBinding: Binding<String> { _inputValue.projectedValue }

    private var _fromUnit = State(initialValue: "km")
    private var fromUnit: String {
        get { _fromUnit.wrappedValue }
        nonmutating set { _fromUnit.wrappedValue = newValue }
    }
    private var fromBinding: Binding<String> { _fromUnit.projectedValue }

    private var _toUnit = State(initialValue: "mi")
    private var toUnit: String {
        get { _toUnit.wrappedValue }
        nonmutating set { _toUnit.wrappedValue = newValue }
    }
    private var toBinding: Binding<String> { _toUnit.projectedValue }

    var body: some View {
        let availableUnits = UnitConverterEngine.units(for: category)
        let numeric = Double(inputValue) ?? 0
        let output = UnitConverterEngine.convert(numeric, from: fromUnit, to: toUnit, category: category)

        VStack(alignment: .leading, spacing: 11) {
            Picker("Category", selection: categoryBinding) {
                ForEach(UnitCategory.allCases) { Text($0.rawValue).tag($0) }
            }
            .onChange(of: category) { _, next in
                let units = UnitConverterEngine.units(for: next)
                fromUnit = units.first ?? ""
                toUnit = units.count > 1 ? units[1] : (units.first ?? "")
            }

            HStack(spacing: 8) {
                TextField("Value", text: inputBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))

                Picker("", selection: fromBinding) {
                    ForEach(availableUnits, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 72)

                Button {
                    let t = fromUnit
                    fromUnit = toUnit
                    toUnit = t
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .bold))
                        .padding(6)
                        .background(palette.surfaceSubtle, in: Circle())
                }
                .buttonStyle(.plain)

                Picker("", selection: toBinding) {
                    ForEach(availableUnits, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 72)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(inputValue.isEmpty ? "0" : inputValue) \(fromUnit) =")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                Text("\(Self.formatResult(output)) \(toUnit)")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.cyanHighlight)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
        }
        .padding(14)
    }

    private static func formatResult(_ value: Double) -> String {
        if abs(value) >= 1000 || abs(value) < 0.01 && value != 0 {
            return String(format: "%.4g", value)
        }
        return String(format: "%.4f", value).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }
}

// MARK: - 4. File Drop Zone & Quick Shelf Widget

struct FileDropZoneWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _dropTargeted = State(initialValue: false)
    private var dropTargeted: Bool {
        get { _dropTargeted.wrappedValue }
        nonmutating set { _dropTargeted.wrappedValue = newValue }
    }
    private var dropBinding: Binding<Bool> { _dropTargeted.projectedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AuroraBadgePill(text: "\(desktop.droppedFileURLs.count) STAGED", symbol: "tray.and.arrow.down.fill", tint: palette.accentPrimary)
                Spacer()
                Button("Choose Files…") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = true
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK {
                        desktop.addDroppedFiles(panel.urls)
                    }
                }
                .buttonStyle(PillButtonStyle())
            }

            if desktop.droppedFileURLs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(dropTargeted ? palette.cyanHighlight : palette.accentPrimary)
                    Text("Drop Files or Folders Here")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    Text("Pin active files for instant Finder reveal, Open, or Path Copy.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(14)
                .background(
                    (dropTargeted ? palette.accentPrimary.opacity(0.16) : palette.surfaceElevated.opacity(0.6)),
                    in: RoundedRectangle(cornerRadius: 12)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            dropTargeted ? palette.cyanHighlight : palette.borderRim.opacity(0.5),
                            style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        )
                }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(desktop.droppedFileURLs, id: \.self) { url in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Image(systemName: "arrow.up.forward.app")
                                }
                                .buttonStyle(.plain)
                                .help("Open")
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.plain)
                                .help("Reveal in Finder")
                                Button {
                                    desktop.removeDroppedFile(url)
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(palette.textTertiary)
                            }
                            .font(.system(size: 10))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated.opacity(0.74), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
        }
        .padding(14)
        .onDrop(of: [UTType.fileURL], isTargeted: dropBinding) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        desktop.addDroppedFiles([url])
                    }
                }
            }
            return true
        }
    }
}
