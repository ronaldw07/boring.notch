import AppKit
import EventKit
@testable import boringNotch

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

let hour: TimeInterval = 3600
let minute: TimeInterval = 60

/// A UTC time, e.g. `at(2026, 12, 17, 9, 30)`.
func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

func makeCalendar(_ id: String = "work", color: NSColor = .systemBlue) -> CalendarModel {
    CalendarModel(id: id, account: "Google", title: id, color: color, isSubscribed: false, isReminder: false)
}

func makeEvent(_ id: String = "e1", title: String = "Standup", start: Date, length: TimeInterval = hour,
               isAllDay: Bool = false, repeats: Bool = false, uid: String? = nil, modified: Date? = nil,
               location: String? = nil, notes: String? = nil, calendar: CalendarModel = makeCalendar()) -> EventModel {
    EventModel(id: id, start: start, end: start.addingTimeInterval(length), title: title, location: location,
               notes: notes, url: nil, isAllDay: isAllDay, type: .event(.accepted), calendar: calendar,
               participants: [], timeZone: nil, hasRecurrenceRules: repeats, priority: nil,
               externalID: uid, lastModified: modified)
}

func makeRemote(_ id: String = "g1", uid: String = "uid-1", title: String = "Standup", start: Date,
                length: TimeInterval = hour, originalStart: Date? = nil, updated: Date? = nil) -> GoogleEventSnapshot {
    GoogleEventSnapshot(id: id, uid: uid, title: title, location: nil, start: start,
                        end: start.addingTimeInterval(length), originalStart: originalStart,
                        isAllDay: false, updated: updated)
}

/// An in-memory calendar with the same rules the app relies on.
final class FakeCalendar: CalendarServiceProviding {
    var stored: [EventModel]
    var isReadOnly = false
    private(set) var deleted: [String] = []

    init(_ events: [EventModel]) { stored = events }

    func requestAccess(to type: EKEntityType) async throws -> Bool { true }
    func calendars() async -> [CalendarModel] { [makeCalendar()] }
    func pullRemoteChanges() {}
    func setReminderCompleted(reminderID: String, completed: Bool) async {}
    var newEventCalendarTitle: String? { "work" }
    var newEventCalendarID: String? { "work" }
    var editableEventCalendarIDs: Set<String> { isReadOnly ? [] : ["work"] }

    func events(from start: Date, to end: Date, calendars: [String]) async -> [EventModel] {
        stored.filter { $0.start < end && $0.end > start }.sorted { $0.start < $1.start }
    }

    func canEdit(id: String, originalStart: Date) -> Bool {
        !isReadOnly && stored.contains { $0.id == id && $0.start == originalStart }
    }

    func deleteEvent(id: String, originalStart: Date, scope: EventScope) async -> Bool {
        deleteEventNow(id: id, originalStart: originalStart, scope: scope)
    }

    func deleteEventNow(id: String, originalStart: Date, scope: EventScope) -> Bool {
        guard canEdit(id: id, originalStart: originalStart) else { return false }
        let taken = PendingDeletion(token: UUID(), id: id, originalStart: originalStart, scope: scope)
        stored = stored.filter { !taken.covers(id: $0.id, start: $0.start) }
        deleted = deleted + [id]
        return true
    }

    func updateEvent(id: String, originalStart: Date, edit: EventEdit, scope: EventScope) async -> ChangedOccurrence? {
        guard canEdit(id: id, originalStart: originalStart) else { return nil }
        stored = stored.map { event in
            guard event.id == id, event.start == originalStart else { return event }
            return makeEvent(id, title: edit.title, start: edit.start, length: edit.end.timeIntervalSince(edit.start),
                             isAllDay: edit.isAllDay, repeats: event.hasRecurrenceRules,
                             location: edit.location, notes: edit.notes)
        }
        return ChangedOccurrence(id: id, start: edit.start)
    }

    func createEvent(title: String, start: Date, end: Date, calendarID: String?, location: String?, notes: String?,
                     repeats: EventRepeat, reminderMinutes: Int?, isAllDay: Bool) async -> String? {
        guard !isReadOnly else { return nil }
        let id = "new-\(stored.count)"
        stored = stored + [makeEvent(id, title: title, start: start, length: end.timeIntervalSince(start),
                                     isAllDay: isAllDay, location: location, notes: notes)]
        return id
    }
}
