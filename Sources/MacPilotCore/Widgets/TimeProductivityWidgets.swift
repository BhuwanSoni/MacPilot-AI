import SwiftUI

// MARK: - 1. World Clock Widget

struct WorldClockWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.auroraPalette) private var palette

    private static let curatedCities: [(id: String, city: String)] = [
        ("America/New_York", "New York"),
        ("America/Los_Angeles", "San Francisco"),
        ("Europe/London", "London"),
        ("Europe/Paris", "Paris"),
        ("Asia/Dubai", "Dubai"),
        ("Asia/Kolkata", "New Delhi / Jaipur"),
        ("Asia/Singapore", "Singapore"),
        ("Asia/Tokyo", "Tokyo"),
        ("Australia/Sydney", "Sydney"),
        ("UTC", "UTC")
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    AuroraBadgePill(text: "\(desktop.worldClockZoneIDs.count) CITIES", symbol: "globe.asia.australia.fill", tint: palette.cyanHighlight)
                    Spacer()
                    Menu {
                        ForEach(Self.curatedCities, id: \.id) { city in
                            Button(city.city) {
                                desktop.addWorldClock(identifier: city.id)
                            }
                            .disabled(desktop.worldClockZoneIDs.contains(city.id))
                        }
                    } label: {
                        Label("Add City", systemImage: "plus")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.accentPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.accentPrimary.opacity(0.14), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(desktop.worldClockZoneIDs, id: \.self) { zoneID in
                            worldRow(zoneID: zoneID, now: context.date)
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func worldRow(zoneID: String, now: Date) -> some View {
        let tz = TimeZone(identifier: zoneID) ?? .current
        let cityName = Self.curatedCities.first(where: { $0.id == zoneID })?.city
            ?? zoneID.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") }
            ?? zoneID
        let hour = calendar(for: tz).component(.hour, from: now)
        let isDay = (6..<19).contains(hour)
        let diffHours = Double(tz.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600.0
        let diffText = diffHours == 0 ? "Local" : String(format: "%+.1fh", diffHours).replacingOccurrences(of: ".0", with: "")

        HStack(spacing: 10) {
            Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                .font(.system(size: 12))
                .foregroundStyle(isDay ? palette.warmAccent : palette.accentSecondary)
                .frame(width: 24, height: 24)
                .background((isDay ? palette.warmAccent : palette.accentSecondary).opacity(0.14), in: Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(cityName)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text("\(tz.abbreviation(for: now) ?? "GMT") · \(diffText)")
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            Text(formattedTime(now, timeZone: tz))
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)

            if desktop.worldClockZoneIDs.count > 1 {
                Button {
                    desktop.removeWorldClock(identifier: zoneID)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(palette.textTertiary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
    }

    private func calendar(for tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    private func formattedTime(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = settingsStore.settings.clockUse24Hour ? "HH:mm" : "h:mm a"
        return formatter.string(from: date)
    }
}

// MARK: - 2. Countdown Widget

struct CountdownWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _showComposer = State(initialValue: false)
    private var showComposer: Bool {
        get { _showComposer.wrappedValue }
        nonmutating set { _showComposer.wrappedValue = newValue }
    }
    private var _newTitle = State(initialValue: "")
    private var newTitle: String {
        get { _newTitle.wrappedValue }
        nonmutating set { _newTitle.wrappedValue = newValue }
    }
    private var titleBinding: Binding<String> { _newTitle.projectedValue }

    private var _newDate = State(initialValue: Date().addingTimeInterval(7 * 86_400))
    private var newDate: Date {
        get { _newDate.wrappedValue }
        nonmutating set { _newDate.wrappedValue = newValue }
    }
    private var dateBinding: Binding<Date> { _newDate.projectedValue }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    AuroraBadgePill(text: "\(desktop.countdowns.count) EVENTS", symbol: "hourglass", tint: palette.accentPrimary)
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.25)) { showComposer.toggle() }
                    } label: {
                        Label(showComposer ? "Close" : "New Event", systemImage: showComposer ? "xmark" : "plus")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                    }
                    .buttonStyle(PillButtonStyle(prominent: showComposer))
                }

                if showComposer {
                    VStack(spacing: 8) {
                        TextField("Event title (e.g. Exam, Release)", text: titleBinding)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                        DatePicker("Date", selection: dateBinding, displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                        HStack {
                            Spacer()
                            Button("Add Countdown") {
                                _ = desktop.addCountdown(title: newTitle, targetDate: newDate)
                                newTitle = ""
                                showComposer = false
                            }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        }
                    }
                    .padding(10)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                }

                if desktop.countdowns.isEmpty {
                    AuroraStatusEmptyView(
                        symbol: "calendar.badge.clock",
                        title: "No countdowns yet",
                        message: "Add an upcoming deadline, trip, or exam milestone."
                    )
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(desktop.countdowns) { item in
                                countdownCard(item, now: context.date)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func countdownCard(_ item: DesktopCountdownItem, now: Date) -> some View {
        let delta = item.targetDate.timeIntervalSince(now)
        let isPast = delta <= 0
        let absDelta = max(0, Int(delta))
        let days = absDelta / 86_400
        let hours = (absDelta % 86_400) / 3600
        let minutes = (absDelta % 3600) / 60
        let seconds = absDelta % 60
        let tint = Color(hex: item.accentHex)

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(item.targetDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            if isPast {
                AuroraBadgePill(text: "REACHED", tint: .green)
            } else {
                HStack(spacing: 4) {
                    if days > 0 { timeBox("\(days)", unit: "D", tint: tint) }
                    timeBox(String(format: "%02d", hours), unit: "H", tint: tint)
                    timeBox(String(format: "%02d", minutes), unit: "M", tint: tint)
                    if days == 0 { timeBox(String(format: "%02d", seconds), unit: "S", tint: palette.cyanHighlight) }
                }
            }

            Button {
                desktop.removeCountdown(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 9.5))
                    .foregroundStyle(palette.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
    }

    private func timeBox(_ value: String, unit: String, tint: Color) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            Text(unit)
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
        }
        .frame(width: 26, height: 30)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: - 3. Habit Tracker Widget

struct HabitTrackerWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _newHabitTitle = State(initialValue: "")
    private var newHabitTitle: String {
        get { _newHabitTitle.wrappedValue }
        nonmutating set { _newHabitTitle.wrappedValue = newValue }
    }
    private var habitBinding: Binding<String> { _newHabitTitle.projectedValue }

    var body: some View {
        let doneCount = desktop.habits.filter { $0.isCompleted() }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AuroraBadgePill(text: "\(doneCount)/\(desktop.habits.count) TODAY", symbol: "flame.fill", tint: palette.warmAccent)
                Spacer()
                TextField("New habit…", text: habitBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5))
                    .frame(maxWidth: 140)
                    .onSubmit {
                        desktop.addHabit(title: newHabitTitle)
                        newHabitTitle = ""
                    }
                Button {
                    desktop.addHabit(title: newHabitTitle)
                    newHabitTitle = ""
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(newHabitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(desktop.habits) { habit in
                        habitRow(habit)
                    }
                }
            }
        }
        .padding(14)
    }

    private func habitRow(_ habit: DesktopHabitItem) -> some View {
        let todayDone = habit.isCompleted()
        let streak = habit.currentStreak()
        let tint = Color(hex: habit.accentHex)

        return HStack(spacing: 9) {
            Button {
                withAnimation(.spring(response: 0.22)) {
                    desktop.toggleHabitToday(id: habit.id)
                }
            } label: {
                Image(systemName: todayDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(todayDone ? tint : palette.textTertiary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(habit.title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .strikethrough(todayDone, color: palette.textTertiary)

                // Last 7 days dot row
                HStack(spacing: 4) {
                    ForEach((0..<7).reversed(), id: \.self) { daysAgo in
                        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
                        let hit = habit.isCompleted(on: day)
                        Circle()
                            .fill(hit ? tint : palette.surfaceSubtle)
                            .frame(width: 6, height: 6)
                    }
                    Text("\(streak)d streak")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(streak > 0 ? palette.warmAccent : palette.textTertiary)
                        .padding(.leading, 4)
                }
            }

            Spacer()

            Button {
                desktop.removeHabit(id: habit.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 9.5))
                    .foregroundStyle(palette.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
    }
}

// MARK: - 4. Year & Time Progress Widget

struct YearProgressWidget: View {
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let stats = Self.computeStats(for: context.date)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    AuroraRingGauge(
                        progress: stats.yearFraction,
                        valueText: String(format: "%.1f%%", stats.yearFraction * 100),
                        label: "\(stats.year)",
                        symbol: "calendar",
                        tint: palette.accentPrimary,
                        secondaryTint: palette.cyanHighlight,
                        lineWidth: 7
                    )
                    .frame(width: 96, height: 96)

                    VStack(alignment: .leading, spacing: 7) {
                        AuroraMetricTile(
                            symbol: "sun.max.fill",
                            label: "Day Progress",
                            value: "\(Int((stats.dayFraction * 100).rounded()))%",
                            tint: palette.warmAccent
                        )
                        AuroraMetricTile(
                            symbol: "calendar.badge.clock",
                            label: "Days Remaining",
                            value: "\(stats.daysRemaining) days",
                            detail: "Day \(stats.dayOfYear)/\(stats.totalDaysInYear)",
                            tint: palette.cyanHighlight
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("MONTH & WEEK")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(palette.textTertiary)
                    progressRow(title: stats.monthName, fraction: stats.monthFraction, tint: palette.accentSecondary)
                    progressRow(title: "Week \(stats.weekOfYear)", fraction: stats.weekFraction, tint: palette.cyanHighlight)
                }
            }
            .padding(14)
        }
    }

    private func progressRow(title: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surfaceSubtle)
                    Capsule()
                        .fill(LinearGradient(colors: [tint, palette.accentPrimary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, bar.size.width * CGFloat(min(1, max(0, fraction)))))
                }
            }
            .frame(height: 6)
        }
    }

    nonisolated static func computeStats(for date: Date) -> (
        year: Int,
        dayOfYear: Int,
        totalDaysInYear: Int,
        daysRemaining: Int,
        yearFraction: Double,
        monthName: String,
        monthFraction: Double,
        weekOfYear: Int,
        weekFraction: Double,
        dayFraction: Double
    ) {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: date) ?? 1
        let yearRange = cal.range(of: .day, in: .year, for: date)
        let totalDaysInYear = yearRange?.count ?? 365
        let daysRemaining = max(0, totalDaysInYear - dayOfYear)
        let yearFraction = Double(dayOfYear) / Double(totalDaysInYear)

        let dayOfMonth = cal.component(.day, from: date)
        let totalMonthDays = cal.range(of: .day, in: .month, for: date)?.count ?? 30
        let monthFraction = Double(dayOfMonth) / Double(totalMonthDays)
        let monthName = date.formatted(.dateTime.month(.wide))

        let weekday = cal.component(.weekday, from: date)
        let weekFraction = Double(weekday) / 7.0
        let weekOfYear = cal.component(.weekOfYear, from: date)

        let comps = cal.dateComponents([.hour, .minute, .second], from: date)
        let secondsToday = Double((comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0))
        let dayFraction = secondsToday / 86_400.0

        return (year, dayOfYear, totalDaysInYear, daysRemaining, yearFraction, monthName, monthFraction, weekOfYear, weekFraction, dayFraction)
    }
}

// MARK: - 5. Stopwatch & Quick Timer Widget

struct StopwatchTimerWidget: View {
    @EnvironmentObject private var notifications: NotificationService
    @Environment(\.auroraPalette) private var palette

    private var _mode = State(initialValue: 0) // 0 = Stopwatch, 1 = Timer
    private var mode: Int {
        get { _mode.wrappedValue }
        nonmutating set { _mode.wrappedValue = newValue }
    }
    private var modeBinding: Binding<Int> { _mode.projectedValue }

    private var _swRunning = State(initialValue: false)
    private var swRunning: Bool {
        get { _swRunning.wrappedValue }
        nonmutating set { _swRunning.wrappedValue = newValue }
    }
    private var _swAccumulated = State<TimeInterval>(initialValue: 0)
    private var swAccumulated: TimeInterval {
        get { _swAccumulated.wrappedValue }
        nonmutating set { _swAccumulated.wrappedValue = newValue }
    }
    private var _swStart = State<Date?>(initialValue: nil)
    private var swStart: Date? {
        get { _swStart.wrappedValue }
        nonmutating set { _swStart.wrappedValue = newValue }
    }
    private var _laps = State<[TimeInterval]>(initialValue: [])
    private var laps: [TimeInterval] {
        get { _laps.wrappedValue }
        nonmutating set { _laps.wrappedValue = newValue }
    }

    private var _timerDuration = State<TimeInterval>(initialValue: 300)
    private var timerDuration: TimeInterval {
        get { _timerDuration.wrappedValue }
        nonmutating set { _timerDuration.wrappedValue = newValue }
    }
    private var _timerEndDate = State<Date?>(initialValue: nil)
    private var timerEndDate: Date? {
        get { _timerEndDate.wrappedValue }
        nonmutating set { _timerEndDate.wrappedValue = newValue }
    }
    private var _timerNotified = State(initialValue: false)
    private var timerNotified: Bool {
        get { _timerNotified.wrappedValue }
        nonmutating set { _timerNotified.wrappedValue = newValue }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: (swRunning || timerEndDate != nil) ? 0.1 : 1.0)) { context in
            VStack(spacing: 11) {
                Picker("Mode", selection: modeBinding) {
                    Text("Stopwatch").tag(0)
                    Text("Timer").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    stopwatchView(now: context.date)
                } else {
                    quickTimerView(now: context.date)
                }
            }
            .padding(14)
        }
    }

    private func stopwatchView(now: Date) -> some View {
        let elapsed = swAccumulated + (swRunning ? (swStart.map { now.timeIntervalSince($0) } ?? 0) : 0)
        return VStack(spacing: 10) {
            Text(formatStopwatch(elapsed))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)

            HStack(spacing: 8) {
                Button(swRunning ? "Pause" : "Start") {
                    if swRunning {
                        swAccumulated += swStart.map { Date().timeIntervalSince($0) } ?? 0
                        swStart = nil
                        swRunning = false
                    } else {
                        swStart = Date()
                        swRunning = true
                    }
                }
                .buttonStyle(PillButtonStyle(prominent: true))

                Button("Lap") {
                    laps.insert(elapsed, at: 0)
                }
                .buttonStyle(PillButtonStyle())
                .disabled(elapsed == 0)

                Button("Reset") {
                    swRunning = false
                    swStart = nil
                    swAccumulated = 0
                    laps.removeAll()
                }
                .buttonStyle(PillButtonStyle())
            }

            if !laps.isEmpty {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(laps.prefix(6).enumerated()), id: \.offset) { idx, lap in
                            HStack {
                                Text("Lap \(laps.count - idx)")
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Text(formatStopwatch(lap))
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.cyanHighlight)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
        }
    }

    private func quickTimerView(now: Date) -> some View {
        let remaining = timerEndDate.map { max(0, $0.timeIntervalSince(now)) } ?? timerDuration
        let progress = timerDuration > 0 ? remaining / timerDuration : 0

        if timerEndDate != nil && remaining <= 0.1 && !timerNotified {
            DispatchQueue.main.async {
                timerNotified = true
                timerEndDate = nil
                Task {
                    await notifications.schedule(
                        title: "Timer Finished",
                        body: "Desktop Quick Timer completed.",
                        after: 0.2
                    )
                }
            }
        }

        return VStack(spacing: 10) {
            AuroraRingGauge(
                progress: progress,
                valueText: formatMMSS(remaining),
                label: timerEndDate == nil ? "READY" : "RUNNING",
                tint: palette.cyanHighlight,
                secondaryTint: palette.accentPrimary,
                lineWidth: 6.5
            )
            .frame(width: 98, height: 98)

            HStack(spacing: 5) {
                ForEach([1, 5, 10, 25], id: \.self) { mins in
                    Button("\(mins)m") {
                        timerDuration = TimeInterval(mins * 60)
                        timerEndDate = nil
                        timerNotified = false
                    }
                    .buttonStyle(PillButtonStyle(prominent: Int(timerDuration) == mins * 60 && timerEndDate == nil))
                }
            }

            HStack(spacing: 8) {
                Button(timerEndDate == nil ? "Start" : "Stop") {
                    if timerEndDate == nil {
                        timerNotified = false
                        timerEndDate = Date().addingTimeInterval(timerDuration)
                    } else {
                        timerDuration = max(1, remaining)
                        timerEndDate = nil
                    }
                }
                .buttonStyle(PillButtonStyle(prominent: true))

                Button("Reset") {
                    timerEndDate = nil
                    timerNotified = false
                    timerDuration = 300
                }
                .buttonStyle(PillButtonStyle())
            }
        }
    }

    private func formatStopwatch(_ value: TimeInterval) -> String {
        let mins = Int(value) / 60
        let secs = Int(value) % 60
        let tenths = Int((value * 10).truncatingRemainder(dividingBy: 10))
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }

    private func formatMMSS(_ value: TimeInterval) -> String {
        let total = max(0, Int(ceil(value)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
