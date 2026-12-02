//
//  GoogleCalendarManager.swift
//  boringNotch
//
//  The parts of Google Calendar the Mac's calendar can't do: answering an
//  invite, a new event with guests or a Meet link, and event colors. Uses
//  the Google sign-in from Settings. Events are found on Google by their
//  iCalendar UID, which the Mac's copy of a Google event shares.
//

import AppKit
import Foundation

@MainActor
final class GoogleCalendarManager: ObservableObject {
    static let shared = GoogleCalendarManager()

    /// Colors set on events in the range last loaded, by
    /// `GoogleCalendarFormat.key(uid:start:)`.
    @Published private(set) var colors: [String: GoogleEventColor] = [:]
    /// Answers given here, by the same key, shown before the Mac's calendar
    /// catches up with Google.
    @Published private(set) var answers: [String: AttendanceStatus] = [:]
    /// Each calendar's color on Google, by the Mac calendar's id.
    @Published private(set) var calendarColors: [String: NSColor] = [:]
    /// Events as Google has them, by the Mac calendar's id; only calendars
    /// that read without error are here.
    @Published private(set) var remoteEvents: [String: [GoogleEventSnapshot]] = [:]
    private var liveRange: (start: Date, end: Date, calendars: [CalendarModel])?
    private var liveTask: Task<Void, Never>?
    private static let liveInterval: Duration = .seconds(3)
    /// The calendar list (names, colors) changes rarely; re-read it this often.
    private static let calendarListMaxAge: TimeInterval = 60
    private var calendarListLoadedAt: Date?

    private struct Entry {
        let id: String
        let names: Set<String>
        let color: NSColor?
    }

    /// The account's calendars, fetched once.
    private var calendarList: [Entry]?
    private let google = GoogleTasksManager.shared
    private static let base = "https://www.googleapis.com/calendar/v3"

    private init() {}

    var isAvailable: Bool { google.isSignedIn && google.hasCalendarAccess }

    // MARK: - Calendars

    private func calendars() async throws -> [Entry] {
        if let calendarList { return calendarList }
        let reply = try await request("GET", "/users/me/calendarList?maxResults=250")
        let entries = (reply["items"] as? [[String: Any]] ?? []).compactMap { item -> Entry? in
            guard let id = item["id"] as? String else { return nil }
            let names = [id, item["summary"] as? String, item["summaryOverride"] as? String].compactMap { $0 }
            let color = (item["backgroundColor"] as? String).flatMap(NSColor.init(googleHex:))
            return Entry(id: id, names: Set(names), color: color)
        }
        calendarList = entries
        calendarListLoadedAt = Date()
        return entries
    }

    /// The Google calendar a Mac calendar mirrors: matched by name, which is
    /// the address for the main calendar. Nil for iCloud and the like.
    func googleCalendarID(for model: CalendarModel) async -> String? {
        guard isAvailable else { return nil }
        return try? await calendars().first { $0.names.contains(model.title) }?.id
    }

    /// The occurrence on Google and the calendar it's in.
    private func find(_ event: EventModel) async throws -> (calendarID: String, item: [String: Any])? {
        guard let uid = event.externalID else { return nil }
        return try await find(uid: uid, start: event.start, in: event.calendar)
    }

    private func find(uid: String, start: Date, in model: CalendarModel) async throws -> (calendarID: String, item: [String: Any])? {
        guard let calendarID = await googleCalendarID(for: model) else { return nil }
        var query = URLComponents()
        query.queryItems = [
            .init(name: "iCalUID", value: uid),
            .init(name: "singleEvents", value: "true"),
            .init(name: "timeMin", value: GoogleCalendarFormat.timestamp(start.addingTimeInterval(-60))),
            .init(name: "timeMax", value: GoogleCalendarFormat.timestamp(start.addingTimeInterval(60))),
        ]
        let reply = try await request("GET", "/calendars/\(Self.escaped(calendarID))/events?\(query.percentEncodedQuery ?? "")")
        let items = reply["items"] as? [[String: Any]] ?? []
        let match = items.first { GoogleCalendarFormat.start(of: $0) == start } ?? items.first
        return match.map { (calendarID, $0) }
    }

    /// Like `find`, but waits for the Mac to hand a just-moved event over
    /// to Google: tries again every few seconds for up to a minute.
    private func findAfterSync(uid: String, start: Date, in model: CalendarModel) async throws -> (calendarID: String, item: [String: Any])? {
        for attempt in 0..<Self.syncAttempts {
            if attempt > 0 { try await Task.sleep(for: Self.syncRetryDelay) }
            if let found = try await find(uid: uid, start: start, in: model) { return found }
        }
        return nil
    }

    private static let syncAttempts = 20
    private static let syncRetryDelay: Duration = .seconds(3)

    // MARK: - Changes

    /// Answers an invite for this occurrence. Shown at once, put back if
    /// Google won't take it.
    func respond(to event: EventModel, with status: AttendanceStatus) async -> Bool {
        guard let uid = event.externalID else { return false }
        let key = GoogleCalendarFormat.key(uid: uid, start: event.start)
        let previous = answers[key]
        answers[key] = status
        do {
            guard let (calendarID, item) = try await find(event), let id = item["id"] as? String,
                  let attendees = GoogleCalendarFormat.attendees(item["attendees"] as? [[String: Any]] ?? [], answering: status)
            else {
                answers[key] = previous
                return false
            }
            _ = try await request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(id))",
                                  body: ["attendees": attendees])
            return true
        } catch {
            answers[key] = previous
            NSLog("GoogleCalendar: couldn't RSVP: \(error)")
            return false
        }
    }

    /// Sends a move straight to Google, so it shows there in about a second
    /// instead of waiting on the Mac's own upload. One timed occurrence;
    /// the Mac's upload that follows carries the same times.
    func pushMove(of event: EventModel, to start: Date, end: Date) async {
        guard isAvailable, !event.isAllDay else { return }
        func time(_ date: Date) -> [String: Any] {
            var value: [String: Any] = ["dateTime": GoogleCalendarFormat.timestamp(date)]
            if let zone = event.timeZone { value["timeZone"] = zone.identifier }
            return value
        }
        do {
            guard let (calendarID, item) = try await find(event), let id = item["id"] as? String else { return }
            _ = try await request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(id))",
                                  body: ["start": time(start), "end": time(end)])
        } catch {
            NSLog("GoogleCalendar: couldn't send move: \(error)")
        }
    }

    /// Sets this occurrence's color; nil goes back to the calendar's.
    func setColor(_ color: GoogleEventColor?, of event: EventModel) async -> Bool {
        guard let uid = event.externalID else { return false }
        return await setColor(color, uid: uid, start: event.start, in: event.calendar, waitsForSync: false)
    }

    /// Sets the color of the occurrence at `start` in `model`. Shown at once
    /// and put back if Google won't take it. `waitsForSync` is for an event
    /// the Mac has just moved or changed, which Google may not have yet.
    func setColor(_ color: GoogleEventColor?, uid: String, start: Date, in model: CalendarModel,
                  waitsForSync: Bool) async -> Bool {
        let key = GoogleCalendarFormat.key(uid: uid, start: start)
        let previous = colors[key]
        colors[key] = color
        do {
            let found = waitsForSync
                ? try await findAfterSync(uid: uid, start: start, in: model)
                : try await find(uid: uid, start: start, in: model)
            guard let (calendarID, item) = found, let id = item["id"] as? String else {
                colors[key] = previous
                return false
            }
            _ = try await request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(id))",
                                  body: ["colorId": color.map { String($0.rawValue) } ?? NSNull()])
            return true
        } catch {
            colors[key] = previous
            NSLog("GoogleCalendar: couldn't set color: \(error)")
            return false
        }
    }

    /// Adds an event with guests or a Meet link; invites go out by email.
    /// Returns its id, for undo.
    func create(in calendarID: String, body: [String: Any], addsMeet: Bool) async -> String? {
        do {
            let path = "/calendars/\(Self.escaped(calendarID))/events?sendUpdates=all"
                + (addsMeet ? "&conferenceDataVersion=1" : "")
            let item = try await request("POST", path, body: body)
            // Show its color now, before the shown days next change.
            colors.merge(GoogleCalendarFormat.colors(in: [item])) { $1 }
            return item["id"] as? String
        } catch {
            NSLog("GoogleCalendar: couldn't create event: \(error)")
            return nil
        }
    }

    /// Deletes an event made here, for undo; guests get Google's cancellation.
    func delete(eventID: String, in calendarID: String) async -> Bool {
        do {
            _ = try await request("DELETE", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(eventID))?sendUpdates=all")
            return true
        } catch {
            NSLog("GoogleCalendar: couldn't delete event: \(error)")
            return false
        }
    }

    /// Reads the days shown straight from Google: event colors, each
    /// calendar's color, and the events themselves, so changes made
    /// elsewhere show before the Mac's own sync brings them in.
    func loadColors(from start: Date, to end: Date, calendars models: [CalendarModel]) async {
        liveRange = (start, end, models)
        guard isAvailable else {
            if !colors.isEmpty { colors = [:] }
            if !calendarColors.isEmpty { calendarColors = [:] }
            if !remoteEvents.isEmpty { remoteEvents = [:] }
            return
        }
        if let loaded = calendarListLoadedAt, Date().timeIntervalSince(loaded) > Self.calendarListMaxAge {
            calendarList = nil
        }
        var found: [String: GoogleEventColor] = [:]
        var foundCalendarColors: [String: NSColor] = [:]
        var foundEvents: [String: [GoogleEventSnapshot]] = [:]
        for model in models {
            guard let entry = try? await calendars().first(where: { $0.names.contains(model.title) }) else { continue }
            if let color = entry.color { foundCalendarColors[model.id] = color }
            do {
                let items = try await allEvents(in: entry.id, from: start, to: end)
                found.merge(GoogleCalendarFormat.colors(in: items)) { $1 }
                foundEvents[model.id] = items.compactMap { GoogleCalendarFormat.snapshot(of: $0) }
            } catch {
                NSLog("GoogleCalendar: couldn't load events: \(error)")
            }
        }
        if found != colors { colors = found }
        if foundCalendarColors != calendarColors { calendarColors = foundCalendarColors }
        if foundEvents != remoteEvents { remoteEvents = foundEvents }
    }

    /// Every event between two moments, page by page.
    private func allEvents(in calendarID: String, from start: Date, to end: Date) async throws -> [[String: Any]] {
        var items: [[String: Any]] = []
        var pageToken: String?
        repeat {
            var query = URLComponents()
            query.queryItems = [
                .init(name: "singleEvents", value: "true"),
                .init(name: "timeMin", value: GoogleCalendarFormat.timestamp(start)),
                .init(name: "timeMax", value: GoogleCalendarFormat.timestamp(end)),
                .init(name: "maxResults", value: "2500"),
                .init(name: "fields", value: GoogleCalendarFormat.snapshotFields),
            ] + (pageToken.map { [.init(name: "pageToken", value: $0)] } ?? [])
            let reply = try await request("GET", "/calendars/\(Self.escaped(calendarID))/events?\(query.percentEncodedQuery ?? "")")
            items += reply["items"] as? [[String: Any]] ?? []
            pageToken = reply["nextPageToken"] as? String
        } while pageToken != nil
        return items
    }

    /// Re-reads the days last shown every few seconds, while the calendar
    /// is open.
    func startLiveReads() {
        guard liveTask == nil else { return }
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.liveInterval)
                guard let self, !Task.isCancelled, let range = self.liveRange else { continue }
                await self.loadColors(from: range.start, to: range.end, calendars: range.calendars)
            }
        }
    }

    func stopLiveReads() {
        liveTask?.cancel()
        liveTask = nil
    }

    // MARK: - Requests

    private static func escaped(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/@"))) ?? id
    }

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let url = URL(string: Self.base + path) else { throw GoogleTasksError.server("Bad request.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(try await google.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200 ..< 300).contains(status) else {
            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "Google Calendar request failed."
            throw GoogleTasksError.server(message)
        }
        return json
    }
}

extension NSColor {
    /// "#9a9cff", as Google writes a calendar's color.
    convenience init?(googleHex: String) {
        let hex = googleHex.hasPrefix("#") ? String(googleHex.dropFirst()) : googleHex
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                  green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
