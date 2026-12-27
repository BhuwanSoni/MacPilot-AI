import AppKit
import SwiftUI

struct AppLauncherWidget: View {
    @EnvironmentObject private var launcher: LauncherStore
    @EnvironmentObject private var appModel: AppModel
    private var _group = State(initialValue: "All")
    private var group: String {
        get { _group.wrappedValue }
        nonmutating set { _group.wrappedValue = newValue }
    }
    private var groupBinding: Binding<String> { _group.projectedValue }
    private var _dragging = State(initialValue: false)
    private var dragging: Bool {
        get { _dragging.wrappedValue }
        nonmutating set { _dragging.wrappedValue = newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Picker("Group", selection: groupBinding) {
                    Text("All").tag("All")
                    ForEach(launcher.groups, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().frame(maxWidth: 145)
                Spacer()
                Button { launcher.chooseApplications() } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Add applications")
            }
            if items.isEmpty {
                EmptyStateView(
                    symbol: dragging ? "plus.rectangle.on.folder.fill" : "square.grid.2x2",
                    title: dragging ? "Drop to add" : "No applications",
                    message: "Add .app bundles or drag them here. Names and groups are customizable from the widget menu."
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64, maximum: 82), spacing: 10)], spacing: 12) {
                        ForEach(items) { item in
                            LauncherIcon(item: item)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
            if let error = launcher.errorMessage {
                Text(error).font(.system(size: 9, design: .rounded)).foregroundStyle(.red).lineLimit(2)
            }
        }
        .padding(16)
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { dragging }, set: { dragging = $0 })) { providers in
            launcher.handleDrop(providers: providers)
        }
    }

    private var items: [LauncherItem] {
        group == "All" ? launcher.items : launcher.items(in: group)
    }
}

private struct LauncherIcon: View {
    @EnvironmentObject private var launcher: LauncherStore
    @EnvironmentObject private var appModel: AppModel
    let item: LauncherItem
    private var _renaming = State(initialValue: false)
    private var renaming: Bool {
        get { _renaming.wrappedValue }
        nonmutating set { _renaming.wrappedValue = newValue }
    }
    private var _name = State(initialValue: "")
    private var name: String {
        get { _name.wrappedValue }
        nonmutating set { _name.wrappedValue = newValue }
    }
    private var nameBinding: Binding<String> { _name.projectedValue }

    var body: some View {
        Button { launcher.launch(item) } label: {
            VStack(spacing: 5) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                    .resizable()
                    .frame(width: 43, height: 43)
                Text(item.name)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 24, alignment: .top)
            }
            .frame(width: 68)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.name)
        .contextMenu {
            Button("Launch") { launcher.launch(item) }
            Button("Rename…") { name = item.name; renaming = true }
            Menu("Move to Group") {
                ForEach(["Favorites", "Work", "Utilities", "Creative"], id: \.self) { value in
                    Button(value) { launcher.setGroup(id: item.id, group: value) }
                }
            }
            Divider()
            Button("Remove", role: .destructive) { launcher.remove(id: item.id) }
        }
        .popover(isPresented: Binding(get: { renaming }, set: { renaming = $0 })) {
            HStack {
                TextField("Display name", text: nameBinding).textFieldStyle(.roundedBorder).frame(width: 170)
                Button("Save") {
                    launcher.rename(id: item.id, name: name)
                    renaming = false
                }.buttonStyle(PillButtonStyle(prominent: true))
            }
            .padding(12)
        }
    }
}
