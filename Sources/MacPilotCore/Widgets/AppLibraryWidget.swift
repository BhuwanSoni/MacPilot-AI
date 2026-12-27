import AppKit
import SwiftUI

struct AppLibraryWidget: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var launcher: LauncherStore
    private var _query = State(initialValue: "")
    private var query: String {
        get { _query.wrappedValue }
        nonmutating set { _query.wrappedValue = newValue }
    }
    private var queryBinding: Binding<String> { _query.projectedValue }

    private var filteredApplications: [LauncherItem] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return launcher.appLibrary }
        return launcher.appLibrary.filter {
            $0.name.localizedCaseInsensitiveContains(cleaned)
                || $0.path.localizedCaseInsensitiveContains(cleaned)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Launch anything")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                    Text(launcher.isScanningApplications ? "Scanning applications…" : "\(launcher.appLibrary.count) apps on this Mac")
                        .font(.system(size: 8, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { launcher.refreshApplicationLibrary() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .disabled(launcher.isScanningApplications)
                .help("Refresh installed applications")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Search apps", text: queryBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10, design: .rounded))
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.06), lineWidth: 0.6))

            if launcher.appLibrary.isEmpty {
                VStack(spacing: 9) {
                    if launcher.isScanningApplications {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "square.grid.3x3.square")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(.secondary)
                    }
                    Text(launcher.isScanningApplications ? "Building your app library" : "No applications found")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                    Button("Scan Applications") { launcher.refreshApplicationLibrary() }
                        .buttonStyle(PillButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApplications.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try a different application name.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 67, maximum: 82), spacing: 11)], spacing: 13) {
                        ForEach(filteredApplications) { application in
                            AppLibraryIcon(application: application)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(15)
        .task {
            if launcher.appLibrary.isEmpty { launcher.refreshApplicationLibrary() }
        }
    }
}

private struct AppLibraryIcon: View {
    @EnvironmentObject private var launcher: LauncherStore
    let application: LauncherItem
    private var _hovered = State(initialValue: false)
    private var hovered: Bool {
        get { _hovered.wrappedValue }
        nonmutating set { _hovered.wrappedValue = newValue }
    }

    var body: some View {
        Button { launcher.launch(application) } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(hovered ? 0.10 : 0.045))
                        .frame(width: 51, height: 51)
                    Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 43, height: 43)
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                }
                Text(application.name)
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 23, alignment: .top)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .scaleEffect(hovered ? 1.035 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .help(application.name)
        .contextMenu {
            Button("Open") { launcher.launch(application) }
            Button("Add to Favorites") { launcher.addApplication(url: URL(fileURLWithPath: application.path)) }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: application.path)])
            }
        }
    }
}
