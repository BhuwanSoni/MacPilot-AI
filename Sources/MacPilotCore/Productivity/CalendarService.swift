import EventKit
import Foundation
import SwiftUI

struct CalendarEventItem: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    var notes: String?
    var calendarTitle: String
    var calendarColor: Color
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var events: [CalendarEventItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasAccess = false

    private let store = EKEventStore()

    init() {
        refreshAuthorizationState()
    }

    var todayEvents: [CalendarEventItem] {
        let calendar = Calendar.current
        return events.filter { calendar.isDateInToday($0.start) || ($0.start < Date() && $0.end > Date()) }
    }

    var upcomingEvents: [CalendarEventItem] {
        let now = Date()
        return events.filter { $0.end >= now }.sorted { $0.start < $1.start }
    }

    func requestAccess() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let granted: Bool = try await withCheckedThrowingContinuation { continuation in
                store.requestFullAccessToEvents { granted, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: granted) }
                }
            }
            hasAccess = granted
            if granted { await refresh(daysAhead: 31) }
            else { errorMessage = "Calendar access was not granted. Enable it in System Settings > Privacy & Security > Calendars." }
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshAuthorizationState()
    }

    func refresh(daysAhead: Int = 31) async {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            refreshAuthorizationState()
            return
        }
        isLoading = true
        defer { isLoading = false }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: max(1, daysAhead), to: start) ?? start.addingTimeInterval(86_400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let found = store.events(matching: predicate)
        events = found.map { event in
            CalendarEventItem(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title ?? "Untitled Event",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                location: event.location?.isEmpty == false ? event.location : nil,
                notes: event.notes?.isEmpty == false ? event.notes : nil,
                calendarTitle: event.calendar.title,
                calendarColor: Color(nsColor: event.calendar.color)
            )
        }
        .sorted { $0.start < $1.start }
        errorMessage = nil
    }

    private func refreshAuthorizationState() {
        let status = EKEventStore.authorizationStatus(for: .event)
        hasAccess = status == .fullAccess
        if status == .denied || status == .restricted {
            errorMessage = "Calendar access is unavailable. Enable it in System Settings > Privacy & Security > Calendars."
        }
    }
}
