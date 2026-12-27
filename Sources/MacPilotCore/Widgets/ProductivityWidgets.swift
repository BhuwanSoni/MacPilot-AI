import SwiftUI

struct CalendarWidget: View {
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Date().formatted(.dateTime.month(.wide).year()))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Today · \(Date().formatted(.dateTime.weekday(.wide).month().day()))")
                        .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(PillButtonStyle())
                    .help("Refresh calendar")
            }
            if !calendar.hasAccess {
                EmptyStateView(symbol: "calendar.badge.plus", title: "Connect Calendar", message: "MacPilot uses EventKit and never creates fake events.")
                Button("Allow Calendar Access") { Task { await calendar.requestAccess() } }
                    .buttonStyle(PillButtonStyle(prominent: true)).frame(maxWidth: .infinity)
            } else {
                weekdayRow
                monthGrid
                Divider().opacity(0.25)
                Text("TODAY & UPCOMING").font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(0.9).foregroundStyle(.secondary)
                if upcoming.isEmpty {
                    Text("No upcoming events").font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(upcoming.prefix(6)) { event in
                                HStack(spacing: 7) {
                                    RoundedRectangle(cornerRadius: 1.5).fill(event.calendarColor).frame(width: 3, height: 25)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(event.title).font(.system(size: 9, weight: .semibold, design: .rounded)).lineLimit(1)
                                        Text(event.isAllDay ? "All day" : event.start.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 7, design: .rounded)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }
                }
                Button("Open Calendar Workspace") { appModel.selectedSection = .productivity }
                    .buttonStyle(.plain).font(.system(size: 8, weight: .semibold)).foregroundStyle(appModel.accentColor)
            }
            if let error = calendar.errorMessage {
                Text(error).font(.system(size: 8, design: .rounded)).foregroundStyle(.orange).lineLimit(2)
            }
        }
        .padding(15)
        .task { await refresh() }
    }

    private var weekdayRow: some View {
        HStack(spacing: 2) {
            ForEach(weekSymbols, id: \.self) { symbol in
                Text(symbol).font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
            ForEach(monthDays, id: \.self) { date in
                let hasEvent = calendar.events.contains { Calendar.current.isDate($0.start, inSameDayAs: date) }
                Text("\(Calendar.current.component(.day, from: date))")
                    .font(.system(size: 8, weight: Calendar.current.isDateInToday(date) ? .bold : .regular, design: .rounded))
                    .foregroundStyle(Calendar.current.isDate(date, equalTo: Date(), toGranularity: .month) ? (Calendar.current.isDateInToday(date) ? Color.white : Color.primary) : Color.secondary.opacity(0.48))
                    .frame(maxWidth: .infinity, minHeight: 17)
                    .background(Calendar.current.isDateInToday(date) ? appModel.accentColor : (hasEvent ? appModel.accentColor.opacity(0.08) : .clear), in: RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    private var weekSymbols: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let first = Calendar.current.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var monthDays: [Date] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: Date()) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -leading, to: interval.start) ?? interval.start
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var upcoming: [CalendarEventItem] {
        calendar.events.filter { $0.end >= Date() }.sorted { $0.start < $1.start }
    }

    private func refresh() async {
        if calendar.hasAccess { await calendar.refresh(daysAhead: settingsStore.settings.calendarDaysToShow) }
    }
}

struct NotesWidget: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var appModel: AppModel
    private var _draft = State(initialValue: "")
    private var draft: String {
        get { _draft.wrappedValue }
        nonmutating set { _draft.wrappedValue = newValue }
    }
    private var draftBinding: Binding<String> { _draft.projectedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Quick Note", systemImage: "note.text").font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                Text("\(productivity.notes.count) notes").font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
            }
            TextEditor(text: draftBinding)
                .font(.system(size: 11, design: .rounded))
                .scrollContentBackground(.hidden)
                .padding(7)
                .frame(minHeight: 60, maxHeight: 95)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Write something quickly…").font(.system(size: 10, design: .rounded)).foregroundStyle(.tertiary).padding(12).allowsHitTesting(false)
                    }
                }
            HStack {
                Button("Save Note") {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    _ = productivity.addNote(title: String(text.prefix(40)), body: text, collection: "Quick Notes")
                    draft = ""
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("All Notes") { appModel.selectedSection = .productivity }.buttonStyle(PillButtonStyle())
            }
            Divider().opacity(0.25)
            Text("RECENT").font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(0.9).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(productivity.notes.prefix(5)) { note in
                        Button { appModel.selectedSection = .productivity } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(note.title).font(.system(size: 9, weight: .semibold, design: .rounded)).lineLimit(1)
                                    Text(note.body.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 7, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(note.updatedAt.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
                            }
                            .padding(7).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(15)
    }
}

struct TasksWidget: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var appModel: AppModel
    private var _newTask = State(initialValue: "")
    private var newTask: String {
        get { _newTask.wrappedValue }
        nonmutating set { _newTask.wrappedValue = newValue }
    }
    private var newTaskBinding: Binding<String> { _newTask.projectedValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Tasks", systemImage: "checklist").font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                Text("\(productivity.openTaskCount) open").font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                TextField("Add a task…", text: newTaskBinding).textFieldStyle(.roundedBorder).onSubmit(add)
                Button(action: add) { Image(systemName: "plus") }.buttonStyle(PillButtonStyle(prominent: true))
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(productivity.tasks.prefix(9)) { task in
                        HStack(spacing: 7) {
                            Button { productivity.toggleTask(id: task.id) } label: {
                                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(task.isDone ? .green : .secondary)
                            }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(task.title).font(.system(size: 9, weight: .medium, design: .rounded)).strikethrough(task.isDone).lineLimit(1)
                                if let due = task.dueAt {
                                    Text(due.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 7, design: .rounded)).foregroundStyle(due < Date() && !task.isDone ? .red : .secondary)
                                }
                            }
                            Spacer()
                            Button { productivity.deleteTask(id: task.id) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).font(.system(size: 7)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 7).frame(height: 28)
                        .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            HStack {
                if let error = productivity.storageError { Text(error).font(.system(size: 7)).foregroundStyle(.red).lineLimit(1) }
                Spacer()
                Button("Open Tasks") { appModel.selectedSection = .productivity }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(15)
    }

    private func add() {
        _ = productivity.addTask(title: newTask, collection: "Tasks")
        newTask = ""
    }
}

struct FocusWidget: View {
    @EnvironmentObject private var focus: FocusTimer
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(.primary.opacity(0.07), lineWidth: 7)
                Circle().trim(from: 0, to: focus.progress)
                    .stroke(appModel.accentColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.8), value: focus.progress)
                VStack(spacing: 2) {
                    Text(focus.phase.label.uppercased()).font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(.secondary)
                    Text(focus.formattedTime).font(.system(size: 30, weight: .light, design: .rounded)).monospacedDigit()
                }
            }
            .frame(width: 156, height: 156)
            HStack(spacing: 7) {
                Button(focus.isRunning ? "Pause" : "Start") {
                    focus.isRunning ? focus.pause() : focus.start(
                        workMinutes: settingsStore.settings.focusWorkMinutes,
                        breakMinutes: settingsStore.settings.focusBreakMinutes
                    )
                }.buttonStyle(PillButtonStyle(prominent: true))
                Button("Reset") { focus.reset(workMinutes: settingsStore.settings.focusWorkMinutes) }.buttonStyle(PillButtonStyle())
                Button("Skip") { focus.skip(workMinutes: settingsStore.settings.focusWorkMinutes, breakMinutes: settingsStore.settings.focusBreakMinutes) }.buttonStyle(PillButtonStyle())
            }
            HStack(spacing: 12) {
                Label("\(focus.todaySessions) sessions", systemImage: "checkmark.seal.fill")
                Label("\(focus.todayFocusSeconds / 60) min", systemImage: "hourglass")
            }
            .font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
            if let error = focus.errorMessage { Text(error).font(.system(size: 8)).foregroundStyle(.red).lineLimit(2) }
        }
        .padding(14)
    }
}
