//
//  GoogleCalendarFormat.swift
//  boringNotch
//
//  What Google Calendar's API expects and returns, kept apart from the
//  network code: event colors, repeat rules, a new event's body, an RSVP,
//  and matching Google's events to the Mac's.
//

import AppKit
import Foundation

/// Google Calendar's eleven event colors, by their colorId.
enum GoogleEventColor: Int, CaseIterable {
    case lavender = 1, sage, grape, flamingo, banana, tangerine, peacock, graphite, blueberry, basil, tomato

    var name: String {
        switch self {
        case .lavender: "Lavender"
        case .sage: "Sage"
        case .grape: "Grape"
        case .flamingo: "Flamingo"
        case .banana: "Banana"
        case .tangerine: "Tangerine"
        case .peacock: "Peacock"
        case .graphite: "Graphite"
        case .blueberry: "Blueberry"
        case .basil: "Basil"
        case .tomato: "Tomato"
        }
    }

    private var hex: Int {
        switch self {
        case .lavender: 0x7986CB
        case .sage: 0x33B679
        case .grape: 0x8E24AA
        case .flamingo: 0xE67C73
        case .banana: 0xF6BF26
        case .tangerine: 0xF4511E
        case .peacock: 0x039BE5
        case .graphite: 0x616161
        case .blueberry: 0x3F51B5
        case .basil: 0x0B8043
        case .tomato: 0xD50000
        }
    }

    var color: NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum GoogleCalendarFormat {
    /// The rule Google wants in a new event's `recurrence`.
    static func rrule(_ repeats: EventRepeat) -> String? {
        switch repeats {
        case .never: nil
        case .daily: "RRULE:FREQ=DAILY"
        case .weekdays: "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR"
        case .weekly: "RRULE:FREQ=WEEKLY"
        case .monthly: "RRULE:FREQ=MONTHLY"
        case .yearly: "RRULE:FREQ=YEARLY"
        case .custom(let custom): custom.rrule()
        }
    }

    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// "2026-11-17", for all-day events, in the given calendar's zone.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// Addresses typed into the guests field, split on commas, semicolons
    /// or spaces; anything that isn't an address is dropped.
    static func guestEmails(from text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split(whereSeparator: { ",; \n\t".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { email in
                guard let at = email.firstIndex(of: "@"), at != email.startIndex else { return false }
                let domain = email[email.index(after: at)...]
                return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
            }
            .filter { seen.insert($0.lowercased()).inserted }
    }

    /// A new event for `events.insert`. A Meet link needs
    /// `conferenceDataVersion=1` on the request too.
    static func newEvent(
        title: String, start: Date, end: Date, isAllDay: Bool,
        location: String?, notes: String?, guests: [String], addsMeet: Bool,
        repeats: EventRepeat, reminderMinutes: Int?, color: GoogleEventColor? = nil,
        timeZone: TimeZone = .current, requestID: String = UUID().uuidString,
        calendar: Calendar = .current
    ) -> [String: Any] {
        func time(_ date: Date, endOfAllDay: Bool) -> [String: Any] {
            if isAllDay {
                // Google's all-day end is the day after, exclusive.
                let day = endOfAllDay
                    ? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date.addingTimeInterval(-1))) ?? date
                    : date
                return ["date": Self.day(day, calendar: calendar)]
            }
            // Repeating events need the zone to repeat in.
            return ["dateTime": timestamp(date), "timeZone": timeZone.identifier]
        }
        var body: [String: Any] = [
            "summary": title,
            "start": time(start, endOfAllDay: false),
            "end": time(end, endOfAllDay: true),
        ]
        if let location, !location.isEmpty { body["location"] = location }
        if let notes, !notes.isEmpty { body["description"] = notes }
        if !guests.isEmpty { body["attendees"] = guests.map { ["email": $0] } }
        if addsMeet {
            body["conferenceData"] = ["createRequest": [
                "requestId": requestID,
                "conferenceSolutionKey": ["type": "hangoutsMeet"],
            ]]
        }
        if let rule = rrule(repeats) { body["recurrence"] = [rule] }
        if let color { body["colorId"] = String(color.rawValue) }
        if let reminderMinutes {
            body["reminders"] = ["useDefault": false, "overrides": [["method": "popup", "minutes": reminderMinutes]]]
        }
        return body
    }

    /// Google's word for an answer.
    static func responseStatus(_ status: AttendanceStatus) -> String {
        switch status {
        case .accepted: "accepted"
        case .maybe: "tentative"
        case .declined: "declined"
        case .pending, .unknown: "needsAction"
        }
    }

    /// The event's guest list with your own answer changed, for a PATCH;
    /// Google replaces the whole list, so everyone else is sent back as is.
    /// Nil if you aren't on it.
    static func attendees(_ attendees: [[String: Any]], answering status: AttendanceStatus) -> [[String: Any]]? {
        guard attendees.contains(where: { $0["self"] as? Bool == true }) else { return nil }
        return attendees.map { attendee in
            guard attendee["self"] as? Bool == true else { return attendee }
            var mine = attendee
            mine["responseStatus"] = responseStatus(status)
            return mine
        }
    }

    /// Pairs a Google event with the Mac's copy: the iCalendar UID and the
    /// start, since a repeating event's occurrences share the UID.
    static func key(uid: String, start: Date) -> String {
        "\(uid)|\(Int(start.timeIntervalSince1970))"
    }

    /// The start of an event as Google lists it: a time, or a date for an
    /// all-day event, which starts at local midnight.
    static func start(of item: [String: Any], calendar: Calendar = .current) -> Date? {
        guard let start = item["start"] as? [String: Any] else { return nil }
        if let dateTime = start["dateTime"] as? String {
            return ISO8601DateFormatter().date(from: dateTime)
        }
        if let date = start["date"] as? String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.date(from: date)
        }
        return nil
    }

    /// Colors set on events in a list reply, by `key(uid:start:)`.
    static func colors(in items: [[String: Any]], calendar: Calendar = .current) -> [String: GoogleEventColor] {
        var colors: [String: GoogleEventColor] = [:]
        for item in items {
            guard let uid = item["iCalUID"] as? String,
                  let start = start(of: item, calendar: calendar),
                  let id = (item["colorId"] as? String).flatMap(Int.init),
                  let color = GoogleEventColor(rawValue: id) else { continue }
            colors[key(uid: uid, start: start)] = color
        }
        return colors
    }
}

// MARK: - Events read straight from Google

/// An event as Google has it right now, read directly so a change made on a
/// phone shows before the Mac's own sync brings it in.
struct GoogleEventSnapshot: Equatable {
    let id: String
    let uid: String
    let title: String
    let location: String?
    let start: Date
    let end: Date
    /// For a moved occurrence of a repeating event: where it was before.
    let originalStart: Date?
    let isAllDay: Bool
    let updated: Date?
}

extension GoogleCalendarFormat {
    /// The fields a live read asks for.
    static let snapshotFields = "items(id,iCalUID,status,summary,location,start,end,originalStartTime,updated,colorId),nextPageToken"

    /// A time as Google writes it, with or without fractions of a second.
    static func parseTimestamp(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    /// Nil for cancelled occurrences and anything missing a time.
    static func snapshot(of item: [String: Any], calendar: Calendar = .current) -> GoogleEventSnapshot? {
        guard item["status"] as? String != "cancelled",
              let id = item["id"] as? String,
              let uid = item["iCalUID"] as? String,
              let begins = Self.start(of: item, calendar: calendar),
              let rawEnd = Self.start(of: ["start": item["end"] as Any], calendar: calendar) else { return nil }
        let isAllDay = (item["start"] as? [String: Any])?["date"] != nil
        let original = (item["originalStartTime"] as? [String: Any]).flatMap { Self.start(of: ["start": $0], calendar: calendar) }
        let location = (item["location"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return GoogleEventSnapshot(
            id: id, uid: uid, title: item["summary"] as? String ?? "",
            location: location, start: begins,
            // An all-day end is the next midnight on Google; the Mac's is the
            // last second of the day.
            end: isAllDay ? rawEnd.addingTimeInterval(-1) : rawEnd,
            originalStart: original, isAllDay: isAllDay,
            updated: (item["updated"] as? String).flatMap(parseTimestamp)
        )
    }

    /// Prefix on events only Google has so far: shown, but not editable
    /// until the Mac's calendar has its own copy.
    static let googleOnlyPrefix = "google:"

    /// The Mac's events, with Google's newer version of each where it has
    /// one, events deleted on Google left out, and events only Google has
    /// added. `remote` holds Google's events by the Mac calendar's id, only
    /// for calendars that read without error. A Mac event Google doesn't
    /// have is kept while it's new (`settle`): it may not have reached Google yet.
    static func merged(_ events: [EventModel], with remote: [String: [GoogleEventSnapshot]],
                       calendars: [String: CalendarModel], now: Date = Date(),
                       settle: TimeInterval = 120) -> [EventModel] {
        var used = Set<String>()
        var result: [EventModel] = []
        // A Google event carrying one of these is only ever paired by its id.
        let macUIDs = Set(events.compactMap(\.externalID))
        for event in events {
            guard let items = remote[event.calendar.id] else {
                result.append(event)
                continue
            }
            let sameUID = event.externalID.map { uid in items.filter { $0.uid == uid && !used.contains($0.id) } } ?? []
            let match = sameUID.first { ($0.originalStart ?? $0.start) == event.start }
                ?? sameUID.first { $0.start == event.start }
                ?? (event.hasRecurrenceRules ? nil : sameUID.first)
                // Ids that don't line up, as for a series the Mac has just
                // split: the same title and times in the same calendar.
                ?? items.first { !used.contains($0.id) && !macUIDs.contains($0.uid) && isSameEvent($0, event) }
            guard let match else {
                // One without an id yet can't be looked for on Google: kept.
                let isSettled = event.externalID != nil
                    && (event.lastModified.map { now.timeIntervalSince($0) > settle } ?? false)
                if !isSettled { result.append(event) }
                continue
            }
            used.insert(match.id)
            result.append(newer(match, than: event))
        }
        // Google's old copy of an event just changed on the Mac, while the
        // change uploads: a repeating event moved "this and following" comes
        // back from the Mac as a new series with a new id, and would show
        // twice until Google has it.
        let justChanged = Set(events.filter { event in
            event.lastModified.map { now.timeIntervalSince($0) < settle } ?? false
        }.map { "\($0.calendar.id)|\($0.title)" })
        for (calendarID, items) in remote {
            guard let calendar = calendars[calendarID] else { continue }
            for item in items where !used.contains(item.id) && !justChanged.contains("\(calendarID)|\(item.title)") {
                result.append(EventModel(
                    id: googleOnlyPrefix + item.id, start: item.start, end: item.end,
                    title: item.title, location: item.location, notes: nil, url: nil,
                    isAllDay: item.isAllDay, type: .event(.accepted), calendar: calendar,
                    participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil,
                    externalID: item.uid
                ))
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    /// The same title and times: how Google's copy is told apart when its
    /// id and the Mac's don't line up.
    static func isSameEvent(_ item: GoogleEventSnapshot, _ event: EventModel) -> Bool {
        item.title == event.title && item.start == event.start && item.end == event.end
            && item.isAllDay == event.isAllDay
    }

    /// Google's copy of an event whose id it doesn't share yet (a series the
    /// Mac has just split), by title and times. Never one another Mac event
    /// still stands for, so a fresh duplicate can't pair with its original.
    static func pairedItem(for event: EventModel, in items: [GoogleEventSnapshot],
                           macEvents: [EventModel]) -> GoogleEventSnapshot? {
        items.first { item in
            isSameEvent(item, event) && !macEvents.contains { mac in
                mac.externalID == item.uid && mac.externalID != event.externalID
                    && (!mac.hasRecurrenceRules || mac.start == (item.originalStart ?? item.start))
            }
        }
    }

    /// Google's title, place and (for timed events) time, if Google's copy
    /// changed after the Mac's.
    private static func newer(_ item: GoogleEventSnapshot, than event: EventModel) -> EventModel {
        guard let updated = item.updated, let modified = event.lastModified, updated > modified else { return event }
        let keepsTime = event.isAllDay || item.isAllDay
        return EventModel(
            id: event.id,
            start: keepsTime ? event.start : item.start,
            end: keepsTime ? event.end : item.end,
            title: item.title, location: item.location, notes: event.notes, url: event.url,
            isAllDay: event.isAllDay, type: event.type, calendar: event.calendar,
            participants: event.participants, timeZone: event.timeZone,
            hasRecurrenceRules: event.hasRecurrenceRules, priority: event.priority,
            externalID: event.externalID, lastModified: event.lastModified
        )
    }
}

// MARK: - Moves shown before they're saved

/// A block just dropped. It's shown at its new time at once, whatever the
/// Mac's and Google's copies still say, until both have caught up or the
/// move fails.
struct HeldMove: Equatable {
    let token = UUID()
    let id: String
    /// The iCalendar UID, to hide Google's copy still at the old time.
    let uid: String?
    let from: Date
    let start: Date
    let end: Date
    let isRepeating: Bool

    /// A one-off event by its id; an occurrence of a repeating one by its
    /// id and either time, since the series shares the id.
    func covers(_ event: EventModel) -> Bool {
        event.id == id && (!isRepeating || event.start == from || event.start == start)
    }
}

extension GoogleCalendarFormat {
    /// The shown events with each held move at its new time, and without
    /// Google's copy still at the old time (shown as an event only Google has).
    static func holding(_ moves: [HeldMove], in events: [EventModel]) -> [EventModel] {
        guard !moves.isEmpty else { return events }
        return events.compactMap { event -> EventModel? in
            if event.id.hasPrefix(googleOnlyPrefix),
               moves.contains(where: { $0.uid != nil && $0.uid == event.externalID && $0.from == event.start }) {
                return nil
            }
            guard let move = moves.last(where: { $0.covers(event) }) else { return event }
            return event.moved(to: move.start, end: move.end)
        }
        .sorted { $0.start < $1.start }
    }
}
