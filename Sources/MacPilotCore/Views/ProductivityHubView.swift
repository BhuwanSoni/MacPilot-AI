import SwiftUI

private enum ProductivityTab: String, CaseIterable, Identifiable {
    case calendar = "Calendar"
    case notes = "Notes"
    case tasks = "Tasks"
    case focus = "Focus"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .notes: return "note.text"
        case .tasks: return "checklist"
        case .focus: return "timer"
        }
    }
}

struct ProductivityHubView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var focus: FocusTimer
    @EnvironmentObject private var settingsStore: SettingsStore
    private var _tab = State(initialValue: ProductivityTab.calendar)
    private var tab: ProductivityTab {
        get { _tab.wrappedValue }
        nonmutating set { _tab.wrappedValue = newValue }
    }
    private var tabBinding: Binding<ProductivityTab> { _tab.projectedValue }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("Workspace", selection: tabBinding) {
                ForEach(ProductivityTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 380)
            .padding(.bottom, 12)
            Divider().opacity(0.25)
            Group {
                switch tab {
                case .calendar: CalendarWorkspace()
                case .notes: NotesWorkspace()
                case .tasks: TasksWorkspace()
                case .focus: FocusWorkspace()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            SectionHeading(title: "Productivity", subtitle: "Calendar, notes, tasks, and deliberate focus.")
            Spacer()
            HStack(spacing: 14) {
                MiniStat(value: "\(productivity.openTaskCount)", label: "open tasks")
                MiniStat(value: "\(focus.todaySessions)", label: "focus sessions")
                MiniStat(value: calendar.hasAccess ? "\(calendar.todayEvents.count)" : "—", label: "events today")
            }
        }
        .padding(.bottom, 14)
    }
}

private struct MiniStat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value).font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
            Text(label).font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
        }
    }
}

private struct CalendarWorkspace: View {
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore
    private var _month = State(initialValue: Date())
    private var month: Date {
        get { _month.wrappedValue }
        nonmutating set { _month.wrappedValue = newValue }
    }
    private var _selectedDate = State(initialValue: Date())
    private var selectedDate: Date {
        get { _selectedDate.wrappedValue }
        nonmutating set { _selectedDate.wrappedValue = newValue }
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    monthHeader
                    weekdayHeader
                    monthGrid
                    if let error = calendar.errorMessage {
                        ErrorBanner(message: error) { Task { await calendar.requestAccess() } }
                    }
                }
                .padding(18)
            }
            .frame(maxWidth: 700)
            Divider().opacity(0.25)
            agendaPane
                .frame(minWidth: 300, maxWidth: 390)
        }
        .task { await refresh() }
    }

    private var monthHeader: some View {
        HStack {
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(PillButtonStyle())
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .frame(minWidth: 170)
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(PillButtonStyle())
            Spacer()
            Button("Today") { month = Date(); selectedDate = Date() }.buttonStyle(PillButtonStyle())
            Button(calendar.hasAccess ? "Refresh" : "Connect") {
                Task {
                    if calendar.hasAccess { await calendar.refresh(daysAhead: max(62, settingsStore.settings.calendarDaysToShow)) }
                    else { await calendar.requestAccess() }
                }
            }
            .buttonStyle(PillButtonStyle(prominent: !calendar.hasAccess))
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(monthDates, id: \.self) { date in
                let inMonth = isInMonth(date)
                let selected = Calendar.current.isDate(date, inSameDayAs: selectedDate)
                let events = events(on: date)
                Button {
                    selectedDate = date
                } label: {
                    VStack(spacing: 3) {
                        Text("\(Calendar.current.component(.day, from: date))")
                            .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                            .foregroundStyle(inMonth ? (selected ? Color.white : Color.primary) : Color.secondary.opacity(0.55))
                        HStack(spacing: 2) {
                            ForEach(events.prefix(3)) { event in
                                Circle().fill(event.calendarColor).frame(width: 4, height: 4)
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 45)
                    .background(selected ? appModel.accentColor : Color.primary.opacity(Calendar.current.isDateInToday(date) ? 0.07 : 0.025), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if Calendar.current.isDateInToday(date), !selected {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(appModel.accentColor.opacity(0.4), lineWidth: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var agendaPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                if !calendar.hasAccess {
                    EmptyStateView(symbol: "calendar.badge.exclamationmark", title: "Calendar access required", message: "Connect Calendar to display real Apple Calendar events. MacPilot does not generate placeholder events.")
                    Button("Connect Calendar") { Task { await calendar.requestAccess() } }
                        .buttonStyle(PillButtonStyle(prominent: true))
                } else {
                    let dayEvents = events(on: selectedDate)
                    if dayEvents.isEmpty {
                        EmptyStateView(symbol: "calendar", title: "No events", message: "There are no calendar events on this day.")
                            .frame(height: 180)
                    } else {
                        ForEach(dayEvents) { event in
                            EventRow(event: event)
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let first = Calendar.current.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var monthDates: [Date] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -leading, to: interval.start) ?? interval.start
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private func isInMonth(_ date: Date) -> Bool {
        Calendar.current.isDate(date, equalTo: month, toGranularity: .month)
    }

    private func events(on date: Date) -> [CalendarEventItem] {
        let calendar = Calendar.current
        return self.calendar.events.filter { event in
            if event.isAllDay { return calendar.isDate(event.start, inSameDayAs: date) }
            return calendar.isDate(event.start, inSameDayAs: date)
        }
    }

    private func shiftMonth(_ amount: Int) {
        month = Calendar.current.date(byAdding: .month, value: amount, to: month) ?? month
    }

    private func refresh() async {
        if calendar.hasAccess { await calendar.refresh(daysAhead: max(62, settingsStore.settings.calendarDaysToShow)) }
    }
}

private struct EventRow: View {
    let event: CalendarEventItem
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(event.calendarColor).frame(width: 3, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.system(size: 11, weight: .semibold, design: .rounded))
                Text(event.isAllDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Text(event.calendarTitle)
                    if let location = event.location { Text("· \(location)").lineLimit(1) }
                }
                .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                if let notes = event.notes {
                    Text(notes).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct NotesWorkspace: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var appModel: AppModel
    private var _search = State(initialValue: "")
    private var search: String {
        get { _search.wrappedValue }
        nonmutating set { _search.wrappedValue = newValue }
    }
    private var searchBinding: Binding<String> { _search.projectedValue }
    private var _collection = State(initialValue: "All")
    private var collection: String {
        get { _collection.wrappedValue }
        nonmutating set { _collection.wrappedValue = newValue }
    }
    private var collectionBinding: Binding<String> { _collection.projectedValue }
    private var _selectedID = State<UUID?>(initialValue: nil)
    private var selectedID: UUID? {
        get { _selectedID.wrappedValue }
        nonmutating set { _selectedID.wrappedValue = newValue }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField("Search notes", text: searchBinding).textFieldStyle(.roundedBorder)
                    Button { addNote() } label: { Image(systemName: "plus") }.buttonStyle(PillButtonStyle(prominent: true))
                }
                collectionPicker
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filtered) { note in
                            Button { selectedID = note.id } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.title).font(.system(size: 10, weight: .semibold, design: .rounded)).lineLimit(1)
                                    Text(note.body.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                                    Text("\(note.collection) · \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(selectedID == note.id ? appModel.accentColor.opacity(0.14) : Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14).frame(width: 260)
            Divider().opacity(0.25)
            if let id = selectedID, let note = productivity.notes.first(where: { $0.id == id }) {
                NoteEditorView(note: note).id(note.id)
            } else {
                EmptyStateView(symbol: "note.text", title: "Select a note", message: "Choose a note or create one. Notes are stored in local SQLite.")
            }
        }
        .onAppear { if selectedID == nil { selectedID = productivity.notes.first?.id } }
    }

    private var collectionPicker: some View {
        Picker("Collection", selection: collectionBinding) {
            Text("All").tag("All")
            ForEach(productivity.noteCollections, id: \.self) { Text($0).tag($0) }
        }
        .labelsHidden().frame(maxWidth: .infinity)
    }

    private var filtered: [NoteItem] {
        productivity.notes.filter {
            (collection == "All" || $0.collection == collection) &&
            (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search))
        }
    }

    private func addNote() {
        if let note = productivity.addNote(title: "New Note", body: "", collection: collection == "All" ? "Notes" : collection) {
            selectedID = note.id
        }
    }
}

private struct NoteEditorView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    let note: NoteItem
    private var _title: State<String>
    private var _bodyText: State<String>
    private var _collection: State<String>
    private var _savedAt: State<Date>
    private var title: String {
        get { _title.wrappedValue }
        nonmutating set { _title.wrappedValue = newValue }
    }
    private var bodyText: String {
        get { _bodyText.wrappedValue }
        nonmutating set { _bodyText.wrappedValue = newValue }
    }
    private var collection: String {
        get { _collection.wrappedValue }
        nonmutating set { _collection.wrappedValue = newValue }
    }
    private var savedAt: Date {
        get { _savedAt.wrappedValue }
        nonmutating set { _savedAt.wrappedValue = newValue }
    }
    private var titleBinding: Binding<String> { _title.projectedValue }
    private var bodyTextBinding: Binding<String> { _bodyText.projectedValue }
    private var collectionBinding: Binding<String> { _collection.projectedValue }

    init(note: NoteItem) {
        self.note = note
        _title = State(initialValue: note.title)
        _bodyText = State(initialValue: note.body)
        _collection = State(initialValue: note.collection)
        _savedAt = State(initialValue: note.updatedAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Title", text: titleBinding).font(.system(size: 20, weight: .bold, design: .rounded)).textFieldStyle(.plain)
                Button { save() } label: { Label("Save", systemImage: "checkmark") }.buttonStyle(PillButtonStyle(prominent: true))
                Button { productivity.deleteNote(id: note.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            HStack {
                Image(systemName: "folder").font(.system(size: 9)).foregroundStyle(.secondary)
                TextField("Collection", text: collectionBinding).textFieldStyle(.plain).font(.system(size: 10, design: .rounded))
                Spacer()
                Text("Saved \(savedAt.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
            }
            Divider().opacity(0.2)
            TextEditor(text: bodyTextBinding)
                .font(.system(size: 12, design: .rounded))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(18)
        .onChange(of: title) { _, _ in save() }
        .onChange(of: bodyText) { _, _ in save() }
    }

    private func save() {
        var updated = note
        updated.title = title
        updated.body = bodyText
        updated.collection = collection.isEmpty ? "Notes" : collection
        productivity.updateNote(updated)
        savedAt = Date()
    }
}

private struct TasksWorkspace: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var appModel: AppModel
    private var _newTask = State(initialValue: "")
    private var newTask: String {
        get { _newTask.wrappedValue }
        nonmutating set { _newTask.wrappedValue = newValue }
    }
    private var newTaskBinding: Binding<String> { _newTask.projectedValue }
    private var _collection = State(initialValue: "All")
    private var collection: String {
        get { _collection.wrappedValue }
        nonmutating set { _collection.wrappedValue = newValue }
    }
    private var collectionBinding: Binding<String> { _collection.projectedValue }
    private var _dueDate = State(initialValue: Date())
    private var dueDate: Date {
        get { _dueDate.wrappedValue }
        nonmutating set { _dueDate.wrappedValue = newValue }
    }
    private var dueDateBinding: Binding<Date> { _dueDate.projectedValue }
    private var _useDueDate = State(initialValue: false)
    private var useDueDate: Bool {
        get { _useDueDate.wrappedValue }
        nonmutating set { _useDueDate.wrappedValue = newValue }
    }
    private var useDueDateBinding: Binding<Bool> { _useDueDate.projectedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Add a task…", text: newTaskBinding)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Picker("Collection", selection: collectionBinding) {
                    Text("All").tag("All")
                    ForEach(productivity.taskCollections, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().frame(width: 130)
                Toggle("Due", isOn: useDueDateBinding).toggleStyle(.checkbox)
                DatePicker("", selection: dueDateBinding, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden().disabled(!useDueDate)
                Button("Add", action: add).buttonStyle(PillButtonStyle(prominent: true))
            }
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(filtered) { task in
                        TaskRow(task: task)
                    }
                }
            }
            if let error = productivity.storageError { ErrorBanner(message: error) }
        }
        .padding(18)
    }

    private var filtered: [TaskItem] {
        productivity.tasks.filter { collection == "All" || $0.collection == collection }
    }

    private func add() {
        guard !newTask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        _ = productivity.addTask(title: newTask, collection: collection == "All" ? "Tasks" : collection, dueAt: useDueDate ? dueDate : nil)
        newTask = ""
    }
}

private struct TaskRow: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var appModel: AppModel
    let task: TaskItem

    var body: some View {
        HStack(spacing: 9) {
            Button { productivity.toggleTask(id: task.id) } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isDone ? .green : .secondary)
                    .font(.system(size: 17))
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .strikethrough(task.isDone).foregroundStyle(task.isDone ? .secondary : .primary)
                HStack(spacing: 5) {
                    Text(task.collection)
                    if let due = task.dueAt {
                        Text("·")
                        Label(due.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                            .foregroundStyle(due < Date() && !task.isDone ? .red : .secondary)
                    }
                }.font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { productivity.deleteTask(id: task.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 11).frame(height: 43)
        .background(.primary.opacity(task.isDone ? 0.02 : 0.04), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct FocusWorkspace: View {
    @EnvironmentObject private var focus: FocusTimer
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        HStack(spacing: 35) {
            VStack(spacing: 18) {
                ZStack {
                    Circle().stroke(.primary.opacity(0.07), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: focus.progress)
                        .stroke(appModel.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.8), value: focus.progress)
                    VStack(spacing: 4) {
                        Text(focus.phase.label.uppercased())
                            .font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(.secondary)
                        Text(focus.formattedTime)
                            .font(.system(size: 46, weight: .light, design: .rounded)).monospacedDigit()
                    }
                }
                .frame(width: 230, height: 230)
                HStack(spacing: 9) {
                    Button(focus.isRunning ? "Pause" : "Start") {
                        focus.isRunning ? focus.pause() : focus.start(
                            workMinutes: settingsStore.settings.focusWorkMinutes,
                            breakMinutes: settingsStore.settings.focusBreakMinutes
                        )
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    Button("Reset") { focus.reset(workMinutes: settingsStore.settings.focusWorkMinutes) }.buttonStyle(PillButtonStyle())
                    Button("Skip") { focus.skip(workMinutes: settingsStore.settings.focusWorkMinutes, breakMinutes: settingsStore.settings.focusBreakMinutes) }.buttonStyle(PillButtonStyle())
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                Text("Today").font(.system(size: 20, weight: .bold, design: .rounded))
                HStack(spacing: 12) {
                    FocusStat(value: "\(focus.todaySessions)", label: "sessions", symbol: "checkmark.seal.fill", tint: .green)
                    FocusStat(value: "\(focus.todayFocusSeconds / 60) min", label: "focused", symbol: "hourglass", tint: appModel.accentColor)
                }
                Divider().opacity(0.25)
                Text("Focus uses a low-frequency one-second timer only while running. Completion sound and notification behavior are configurable in Settings.")
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary).frame(maxWidth: 280, alignment: .leading)
                if let error = focus.errorMessage { ErrorBanner(message: error) }
                Spacer()
            }
            .frame(maxWidth: 340, alignment: .leading)
            Spacer()
        }
        .padding(28)
    }
}

private struct FocusStat: View {
    let value: String
    let label: String
    let symbol: String
    let tint: Color
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(tint).font(.system(size: 17))
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                Text(label).font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
    }
}
