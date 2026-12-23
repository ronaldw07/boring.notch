//
//  ShownEvents.swift
//  boringNotch
//
//  What the calendar draws, worked out from the Mac's events, Google's and
//  the tasks. The calendar redraws on every frame while the notch opens and
//  closes, so the result is kept and only worked out again when something
//  it's made from changes.
//

import AppKit
import Foundation

struct ShownEvents {
    /// The events on the days showing: Google's newer copies in, colors on,
    /// hidden ones and tasks' calendar copies out.
    let events: [EventModel]
    /// The copies Google puts in the Mac's calendar of tasks given a time in
    /// Google Calendar, by task id. Google Calendar shows such a task once,
    /// at its time, with a circle to check it off; so does Chora.
    let taskCopies: [String: EventModel]

    /// Everything the result depends on. A new source has to be added here,
    /// or the calendar keeps showing the old result when it changes.
    struct Source: Equatable {
        var macEvents: [EventModel]
        var hidesCompletedReminders = false
        var hidesAllDayEvents = false
        var calendars: [CalendarModel] = []
        var remoteEvents: [String: [GoogleEventSnapshot]] = [:]
        var remoteRange: DateInterval?
        var colors: [String: GoogleEventColor] = [:]
        var calendarColors: [String: NSColor] = [:]
        var hiddenEvents: Set<HiddenGoogleEvent> = []
        var heldMoves: [HeldMove] = []
        var tasks: [GoogleTask] = []
        var days: [Date]
        /// To the minute: an event Google doesn't have is dropped once it's
        /// been settled for a while, with nothing else changing.
        var minute: Date
        var calendar: Calendar = .current
    }

    init(_ source: Source) {
        taskCopies = Self.taskCopies(of: source.tasks, in: source.macEvents, calendar: source.calendar)
        events = Self.events(source, without: taskCopies)
    }

    /// `date` down to its minute, for `Source.minute`.
    static func minute(of date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    private static func events(_ source: Source, without taskCopies: [String: EventModel]) -> [EventModel] {
        let fromMac = EventListView.filteredEvents(events: source.macEvents,
                                                   hidesCompletedReminders: source.hidesCompletedReminders,
                                                   hidesAllDayEvents: source.hidesAllDayEvents)
        let calendars = Dictionary(source.calendars.map { ($0.id, $0) }) { first, _ in first }
        let shown = source.remoteEvents.isEmpty
            ? fromMac
            : GoogleCalendarFormat.merged(fromMac, with: source.remoteEvents, calendars: calendars,
                                          readRange: source.remoteRange, now: source.minute)
        let colored = shown.map { event in
            if let uid = event.externalID,
               let color = source.colors[GoogleCalendarFormat.key(uid: uid, start: event.start)] {
                return event.recolored(color.color)
            }
            if let color = source.calendarColors[event.calendar.id] { return event.recolored(color) }
            return event
        }
        let shownNow = GoogleCalendarFormat.without(source.hiddenEvents, in: colored)
        // After coloring: Google's colors are keyed by the time it still has.
        let held = GoogleCalendarFormat.holding(source.heldMoves, in: shownNow)
        // A timed task's calendar copy shows as the task itself.
        // By id and start: a repeating copy's occurrences share one id.
        let copies = Set(taskCopies.values.map { GoogleCalendarFormat.key(uid: $0.id, start: $0.start) })
        let withoutCopies = copies.isEmpty ? held : held.filter {
            !copies.contains(GoogleCalendarFormat.key(uid: $0.id, start: $0.start))
        }
        // A month is loaded around the day; only the days on screen show.
        return CalendarGrid.events(during: source.days, from: withoutCopies, calendar: source.calendar)
    }

    private static func taskCopies(of tasks: [GoogleTask], in events: [EventModel],
                                   calendar: Calendar) -> [String: EventModel] {
        guard !tasks.isEmpty else { return [:] }
        let byLink = Dictionary(tasks.compactMap { task in
            GoogleCalendarFormat.taskLinkID(in: task.link?.absoluteString).map { ($0, task) }
        }) { first, _ in first }
        var copies: [String: EventModel] = [:]
        for event in events {
            guard let linkID = GoogleCalendarFormat.taskLinkID(in: event.notes) else { continue }
            let sameDay = { (task: GoogleTask) in calendar.isDate(task.due, inSameDayAs: event.start) }
            let task = byLink[linkID].flatMap { sameDay($0) ? $0 : nil }
                ?? tasks.first { $0.title == event.title && sameDay($0) }
            if let task, copies[task.id] == nil { copies[task.id] = event }
        }
        return copies
    }
}

/// Keeps the last result. Asking again with nothing changed is almost free:
/// Swift compares unchanged arrays by where they're stored, not one by one.
final class ShownEventsCache {
    private var last: (source: ShownEvents.Source, result: ShownEvents)?

    func shown(for source: ShownEvents.Source) -> ShownEvents {
        if let last, last.source == source { return last.result }
        let result = ShownEvents(source)
        last = (source, result)
        return result
    }
}
