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

/// How Google Calendar shows colors. Its API still sends a calendar's color
/// from the classic palette, while the app shows the newer color with the
/// same id, then softens it for the dark theme.
enum GoogleCalendarColor {
    /// Classic calendar color → the one Google Calendar shows, by id 1–24.
    private static let modern: [String: String] = [
        "ac725e": "795548", "d06b64": "e67c73", "f83a22": "d50000", "fa573c": "f4511e",
        "ff7537": "ef6c00", "ffad46": "f09300", "42d692": "009688", "16a765": "0b8043",
        "7bd148": "7cb342", "b3dc6c": "c0ca33", "fbe983": "e4c441", "fad165": "f6bf26",
        "92e1c0": "33b679", "9fe1e7": "039be5", "9fc6e7": "4285f4", "4986e7": "3f51b5",
        "9a9cff": "7986cb", "b99aff": "b39ddb", "c2c2c2": "616161", "cabdbf": "a79b8e",
        "cca6ac": "ad1457", "f691b2": "d81b60", "cd74e6": "8e24aa", "a47ae2": "9e69af",
    ]

    /// The color Google Calendar shows for a calendar whose API color is
    /// `hex` ("#9a9cff"). A custom color outside the palette shows as is.
    static func shown(_ hex: String) -> String {
        let bare = (hex.hasPrefix("#") ? String(hex.dropFirst()) : hex).lowercased()
        return modern[bare].map { "#" + $0 } ?? hex
    }

    /// Google's dark theme keeps a color's hue, keeps this much of its
    /// chroma, and lifts its lightness toward the middle.
    private static let darkChroma = 0.7
    private static let darkLightnessScale = 0.48
    private static let darkLightnessFloor = 37.0

    /// Text on every event in Google's dark theme.
    static let darkThemeText = NSColor(srgbRed: 0x19 / 255, green: 0x19 / 255, blue: 0x19 / 255, alpha: 1)

    /// `color` as Google Calendar's dark theme shows it.
    static func darkTheme(_ color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return color }
        var lab = Lab(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
        lab.l = darkLightnessScale * lab.l + darkLightnessFloor
        lab.a *= darkChroma
        lab.b *= darkChroma
        let (red, green, blue) = lab.rgb
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: rgb.alphaComponent)
    }

    /// CIE L*a*b* (D65), converted to and from sRGB.
    private struct Lab {
        var l: Double, a: Double, b: Double
        private static let white = (x: 0.95047, y: 1.0, z: 1.08883)
        private static let edge = 6.0 / 29.0

        init(red: CGFloat, green: CGFloat, blue: CGFloat) {
            func linear(_ c: CGFloat) -> Double {
                let c = Double(c)
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            func f(_ t: Double) -> Double {
                t > pow(Self.edge, 3) ? cbrt(t) : t / (3 * Self.edge * Self.edge) + 4.0 / 29.0
            }
            let (r, g, bl) = (linear(red), linear(green), linear(blue))
            let x = f((0.4124 * r + 0.3576 * g + 0.1805 * bl) / Self.white.x)
            let y = f((0.2126 * r + 0.7152 * g + 0.0722 * bl) / Self.white.y)
            let z = f((0.0193 * r + 0.1192 * g + 0.9505 * bl) / Self.white.z)
            l = 116 * y - 16
            a = 500 * (x - y)
            b = 200 * (y - z)
        }

        var rgb: (CGFloat, CGFloat, CGFloat) {
            func fInverse(_ t: Double) -> Double {
                t > Self.edge ? t * t * t : 3 * Self.edge * Self.edge * (t - 4.0 / 29.0)
            }
            func gamma(_ c: Double) -> CGFloat {
                let c = min(max(c, 0), 1)
                return CGFloat(c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055)
            }
            let fy = (l + 16) / 116
            let x = Self.white.x * fInverse(fy + a / 500)
            let y = Self.white.y * fInverse(fy)
            let z = Self.white.z * fInverse(fy - b / 200)
            return (gamma(3.2406 * x - 1.5372 * y - 0.4986 * z),
                    gamma(-0.9689 * x + 1.8758 * y + 0.0415 * z),
                    gamma(0.0557 * x - 0.2040 * y + 1.0570 * z))
        }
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

    /// Made once: creating one costs more than reading a date with it, and
    /// a month of events has hundreds. Never changed, so safe on any thread.
    private static let wholeSeconds = ISO8601DateFormatter()
    private static let fractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// The start of an event as Google lists it: a time, or a date for an
    /// all-day event, which starts at local midnight.
    static func start(of item: [String: Any], calendar: Calendar = .current) -> Date? {
        guard let start = item["start"] as? [String: Any] else { return nil }
        if let dateTime = start["dateTime"] as? String {
            return wholeSeconds.date(from: dateTime)
        }
        if let date = start["date"] as? String {
            let parts = date.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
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

/// One page of a calendar's events, as a live read uses it.
struct GoogleEventPage: Sendable {
    var events: [GoogleEventSnapshot] = []
    /// Colors set on events, by `GoogleCalendarFormat.key(uid:start:)`.
    var colors: [String: GoogleEventColor] = [:]
    var nextPageToken: String?
}

extension GoogleEventPage {
    /// Reads Google's reply. Slow for a full month: not for the main thread.
    init(_ reply: Data, calendar: Calendar = .current) {
        let json = (try? JSONSerialization.jsonObject(with: reply) as? [String: Any]) ?? [:]
        let items = json["items"] as? [[String: Any]] ?? []
        events = items.compactMap { GoogleCalendarFormat.snapshot(of: $0, calendar: calendar) }
        colors = GoogleCalendarFormat.colors(in: items, calendar: calendar)
        nextPageToken = json["nextPageToken"] as? String
    }
}

extension GoogleCalendarFormat {
    /// The fields a live read asks for.
    static let snapshotFields = "items(id,iCalUID,status,summary,location,start,end,originalStartTime,updated,colorId),nextPageToken"

    /// A time as Google writes it, with or without fractions of a second.
    static func parseTimestamp(_ text: String) -> Date? {
        fractionalSeconds.date(from: text) ?? wholeSeconds.date(from: text)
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
    /// `readRange` is the span Google was read for: an event outside it
    /// can't be missing from the read, so it's kept.
    static func merged(_ events: [EventModel], with remote: [String: [GoogleEventSnapshot]],
                       calendars: [String: CalendarModel], readRange: DateInterval? = nil,
                       now: Date = Date(), settle: TimeInterval = 120) -> [EventModel] {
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
                let wasRead = readRange.map { range in
                    event.start < range.end && (event.end > range.start || event.start >= range.start)
                } ?? true
                if !isSettled || !wasRead { result.append(event) }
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
            // Not the block being moved itself, when it's one only Google has.
            if event.id.hasPrefix(googleOnlyPrefix), moves.contains(where: {
                $0.id != event.id && $0.uid != nil && $0.uid == event.externalID && $0.from == event.start
            }) {
                return nil
            }
            guard let move = moves.last(where: { $0.covers(event) }) else { return event }
            return event.moved(to: move.start, end: move.end)
        }
        .sorted { $0.start < $1.start }
    }
}

// MARK: - Events only Google has so far

/// An event deleted on Google from Chora: Google's copy and the Mac's are
/// both kept off screen, since either can still be in what's loaded.
struct HiddenGoogleEvent: Hashable {
    let uid: String
    /// The occurrence; nil for every one with this id.
    let start: Date?

    init(uid: String, start: Date?) {
        self.uid = uid
        self.start = start
    }

    /// What to hide for a delete: one occurrence of a repeating event, else
    /// everything with its id. Events only Google has are always one
    /// occurrence, as Google lists each one of a series apart.
    init?(deleting event: EventModel, wholeSeries: Bool) {
        guard let uid = event.externalID else { return nil }
        self.uid = uid
        let isOneOccurrence = !wholeSeries
            && (event.hasRecurrenceRules || GoogleCalendarFormat.googleOnlyID(event.id) != nil)
        start = isOneOccurrence ? event.start : nil
    }
}

extension GoogleCalendarFormat {
    /// The id in a Google Tasks link ("https://tasks.google.com/task/<id>"),
    /// from a task's own link or from the note on the copy of a timed task
    /// Google puts in the Mac's calendar.
    static func taskLinkID(in text: String?) -> String? {
        guard let text,
              let range = text.range(of: "tasks\\.google\\.com/task/[A-Za-z0-9_-]+", options: .regularExpression)
        else { return nil }
        return text[range].split(separator: "/").last.map(String.init)
    }

    /// Notes without the block Google adds to an invite with a video call
    /// (between "-::~:~::~…::-" lines), which Google Calendar doesn't show.
    static func withoutInviteBlock(_ notes: String) -> String {
        let lines = notes.components(separatedBy: .newlines)
        let isDivider = { (line: String) in
            line.trimmingCharacters(in: .whitespaces).range(of: "^-::~[:~]*::-$", options: .regularExpression) != nil
        }
        guard let first = lines.firstIndex(where: isDivider) else { return notes }
        let last = lines.lastIndex(where: isDivider).flatMap { $0 > first ? $0 : nil } ?? lines.count - 1
        return (lines[..<first] + lines[(last + 1)...])
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Google's own id for an event only Google has so far; nil for the Mac's.
    static func googleOnlyID(_ eventID: String) -> String? {
        eventID.hasPrefix(googleOnlyPrefix) ? String(eventID.dropFirst(googleOnlyPrefix.count)) : nil
    }

    /// The shown events without the hidden ones, Google's copies and the Mac's.
    static func without(_ hidden: Set<HiddenGoogleEvent>, in events: [EventModel]) -> [EventModel] {
        guard !hidden.isEmpty else { return events }
        return events.filter { event in
            !hidden.contains { gone in
                event.externalID == gone.uid && (gone.start == nil || event.start == gone.start)
            }
        }
    }

    /// Whether a Google event id is this event or one occurrence of it
    /// ("<id>_20261205T190000Z"). Not a series split off from it
    /// ("<id>_R20261205T190000"), which Google keeps as its own event.
    static func isPart(_ itemID: String, of eventID: String) -> Bool {
        guard itemID != eventID else { return true }
        guard itemID.hasPrefix(eventID + "_") else { return false }
        return itemID.dropFirst(eventID.count + 1).first?.isNumber == true
    }

    /// An edit as a Google PATCH body: title, place and notes (emptied ones
    /// cleared) and times. The other kind of time is cleared, since Google
    /// merges what's sent into what it has. Notes are left as Google has
    /// them unless `sendsNotes`: an event read only from Google comes
    /// without its description, so sending none would erase it.
    static func edited(_ edit: EventEdit, sendsNotes: Bool = true, timeZone: TimeZone = .current,
                       calendar: Calendar = .current) -> [String: Any] {
        var body = newEvent(
            title: edit.title, start: edit.start, end: edit.end, isAllDay: edit.isAllDay,
            location: nil, notes: nil, guests: [], addsMeet: false, repeats: .never,
            reminderMinutes: nil, timeZone: timeZone, calendar: calendar
        )
        body["location"] = edit.location ?? ""
        if sendsNotes { body["description"] = edit.notes ?? "" }
        for key in ["start", "end"] {
            guard var time = body[key] as? [String: Any] else { continue }
            if edit.isAllDay {
                time["dateTime"] = NSNull()
                time["timeZone"] = NSNull()
            } else {
                time["date"] = NSNull()
            }
            body[key] = time
        }
        return body
    }
}
