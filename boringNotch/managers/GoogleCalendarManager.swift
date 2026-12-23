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
import os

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
    /// The span `remoteEvents` was read for.
    @Published private(set) var remoteRange: DateInterval?
    private var liveRange: (start: Date, end: Date, calendars: [CalendarModel])?
    /// Bumped when an event is added or taken out here; a read that began
    /// before the change is out of date and dropped.
    private var localChanges = 0
    private var liveTask: Task<Void, Never>?
    /// How many calendars on screen want live reads.
    private var liveReadHolders = 0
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

    private static let log = Logger(subsystem: "com.chora.app", category: "GoogleCalendar")

    var isAvailable: Bool { google.isSignedIn && google.hasCalendarAccess }

    /// Like `isAvailable`, but fetches a sign-in token first if there isn't
    /// one yet: calendar access is only known once Google has sent one.
    private func ensureAvailable() async -> Bool {
        guard google.isSignedIn else { return false }
        if !google.hasCalendarAccess {
            do {
                _ = try await google.validAccessToken()
            } catch {
                Self.log.notice("couldn't get a sign-in token: \(String(describing: error), privacy: .public)")
                return false
            }
        }
        if !google.hasCalendarAccess { Self.log.notice("signed in without calendar access") }
        return google.hasCalendarAccess
    }

    // MARK: - Calendars

    private func calendars() async throws -> [Entry] {
        if let calendarList { return calendarList }
        let reply = try await request("GET", "/users/me/calendarList?maxResults=250")
        let entries = (reply["items"] as? [[String: Any]] ?? []).compactMap { item -> Entry? in
            guard let id = item["id"] as? String else { return nil }
            let names = [id, item["summary"] as? String, item["summaryOverride"] as? String].compactMap { $0 }
            let color = (item["backgroundColor"] as? String)
                .map(GoogleCalendarColor.shown)
                .flatMap(NSColor.init(googleHex:))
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
        // A one-off event is found by its id alone: the Mac's copy and
        // Google's can disagree on the time while the Mac's sync is behind.
        return try await find(uid: uid, start: event.start, in: event.calendar, anyTime: !event.hasRecurrenceRules)
    }

    private func find(uid: String, start: Date, in model: CalendarModel,
                      anyTime: Bool = false) async throws -> (calendarID: String, item: [String: Any])? {
        guard let calendarID = await googleCalendarID(for: model) else { return nil }
        var query = URLComponents()
        query.queryItems = [
            .init(name: "iCalUID", value: uid),
            .init(name: "singleEvents", value: "true"),
        ] + (anyTime ? [] : [
            .init(name: "timeMin", value: GoogleCalendarFormat.timestamp(start.addingTimeInterval(-60))),
            .init(name: "timeMax", value: GoogleCalendarFormat.timestamp(start.addingTimeInterval(60))),
        ])
        let reply = try await request("GET", "/calendars/\(Self.escaped(calendarID))/events?\(query.percentEncodedQuery ?? "")")
        let items = (reply["items"] as? [[String: Any]] ?? []).filter { $0["status"] as? String != "cancelled" }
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
            Self.log.notice("couldn't RSVP: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    enum MoveResult: Equatable {
        /// Google has the new time.
        case saved
        /// Not a Google event (or Google isn't connected): the Mac's own sync handles it.
        case skipped
        /// Google turned it down or kept another time.
        case failed
    }

    /// Sends a move straight to Google, so it shows there in about a second
    /// instead of waiting on the Mac's own upload. One timed occurrence;
    /// the Mac's upload that follows carries the same times. When Google
    /// says requests came too fast, waits and tries again, as Google asks,
    /// unless `isWanted` says the move was undone meanwhile. `macEvents` are
    /// the Mac's events, so a copy isn't mistaken for its original.
    func pushMove(of event: EventModel, to start: Date, end: Date, among macEvents: [EventModel],
                  while isWanted: () -> Bool = { true }) async -> MoveResult {
        guard !event.isAllDay else { return .skipped }
        Self.log.notice("sending move")
        guard await ensureAvailable() else {
            Self.log.notice("move not sent, Google not connected for calendars")
            return .skipped
        }
        for attempt in 0...Self.moveRetries {
            guard isWanted() else {
                Self.log.notice("move not sent, undone")
                return .skipped
            }
            do {
                return try await sendMove(of: event, to: start, end: end, among: macEvents)
            } catch is RateLimited where attempt < Self.moveRetries {
                let wait = Self.backoff(attempt: attempt)
                Self.log.notice("move rate limited, trying again in \(wait, privacy: .public)s")
                try? await Task.sleep(for: .seconds(wait))
            } catch {
                Self.log.notice("couldn't send move: \(String(describing: error), privacy: .public)")
                return .failed
            }
        }
        return .failed
    }

    /// Tries after a rate limit: about 1, 2, 4 and 8 seconds apart.
    private static let moveRetries = 4

    /// Google's truncated exponential backoff: 2^attempt seconds plus up to
    /// a second at random, so retries from several places don't line up.
    private static func backoff(attempt: Int) -> Double {
        min(pow(2, Double(attempt)) + Double.random(in: 0..<1), 32)
    }

    private func sendMove(of event: EventModel, to start: Date, end: Date,
                          among macEvents: [EventModel]) async throws -> MoveResult {
        func time(_ date: Date) -> [String: Any] {
            var value: [String: Any] = ["dateTime": GoogleCalendarFormat.timestamp(date)]
            if let zone = event.timeZone { value["timeZone"] = zone.identifier }
            return value
        }
        let target: (calendarID: String, id: String)
        if let googleID = GoogleCalendarFormat.googleOnlyID(event.id),
           let calendarID = await googleCalendarID(for: event.calendar) {
            target = (calendarID, googleID)
        } else if let (calendarID, item) = try await find(event), let id = item["id"] as? String {
            target = (calendarID, id)
        } else if let paired = await pairedCopy(of: event, among: macEvents) {
            target = paired
        } else {
            Self.log.notice("move not sent, event not found on Google (has id: \(event.externalID != nil, privacy: .public))")
            return .skipped
        }
        let (calendarID, id) = target
        let reply = try await request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(id))",
                                      body: ["start": time(start), "end": time(end)])
        let landed = GoogleCalendarFormat.start(of: reply)
        Self.log.notice("""
            move sent to \(calendarID, privacy: .private) event \(id, privacy: .private): \
            asked \(GoogleCalendarFormat.timestamp(start), privacy: .public), \
            Google has \(landed.map(GoogleCalendarFormat.timestamp) ?? "none", privacy: .public)
            """)
        guard let landed, abs(landed.timeIntervalSince(start)) < 1 else { return .failed }
        return .saved
    }

    /// Google's copy of an event whose id it doesn't share yet (a series the
    /// Mac has just split), found by title and times in the live read.
    private func pairedCopy(of event: EventModel, among macEvents: [EventModel]) async -> (calendarID: String, id: String)? {
        guard let calendarID = await googleCalendarID(for: event.calendar),
              let item = GoogleCalendarFormat.pairedItem(for: event, in: remoteEvents[event.calendar.id] ?? [],
                                                         macEvents: macEvents)
        else { return nil }
        Self.log.notice("found the event on Google by title and time")
        return (calendarID, item.id)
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
            Self.log.notice("couldn't set color: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Adds an event; any invites go out by email. It shows in the Mac
    /// calendar `shownIn` at once, ahead of the next live read and the
    /// Mac's own sync. Returns its id, for undo.
    func create(in calendarID: String, body: [String: Any], addsMeet: Bool,
                shownIn modelID: String? = nil) async -> String? {
        do {
            let path = "/calendars/\(Self.escaped(calendarID))/events?sendUpdates=all"
                + (addsMeet ? "&conferenceDataVersion=1" : "")
            let item = try await request("POST", path, body: body)
            // Show its color now, before the shown days next change.
            colors.merge(GoogleCalendarFormat.colors(in: [item])) { $1 }
            // Only into a calendar already read: a list of just this one
            // would stand for all of Google's events there.
            if let modelID, remoteEvents[modelID] != nil, let snapshot = GoogleCalendarFormat.snapshot(of: item) {
                remoteEvents[modelID]?.append(snapshot)
            }
            localChanges += 1
            return item["id"] as? String
        } catch {
            Self.log.notice("couldn't create event: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Takes an event out of the live read at once, as when its creation is
    /// undone, along with the occurrences of a repeating one. Returns what
    /// it took out, by the Mac calendar's id, so it can be put back.
    @discardableResult
    func forget(eventID: String) -> [String: [GoogleEventSnapshot]] {
        localChanges += 1
        var removed: [String: [GoogleEventSnapshot]] = [:]
        for (modelID, items) in remoteEvents {
            let gone = items.filter { GoogleCalendarFormat.isPart($0.id, of: eventID) }
            guard !gone.isEmpty else { continue }
            removed[modelID] = gone
            remoteEvents[modelID] = items.filter { !GoogleCalendarFormat.isPart($0.id, of: eventID) }
        }
        return removed
    }

    /// Puts back what `forget` took out, where those calendars are still loaded.
    private func putBack(_ removed: [String: [GoogleEventSnapshot]]) {
        localChanges += 1
        for (modelID, items) in removed {
            guard let shown = remoteEvents[modelID] else { continue }
            remoteEvents[modelID] = shown + items.filter { item in !shown.contains { $0.id == item.id } }
        }
    }

    // MARK: - Deleting straight on Google

    /// Deleted here, Google's copy and the Mac's, kept off screen: the Mac's
    /// copy goes with its own next sync.
    @Published private(set) var hiddenEvents: Set<HiddenGoogleEvent> = []

    func hide(_ event: HiddenGoogleEvent) { hiddenEvents.insert(event) }

    func unhide(_ event: HiddenGoogleEvent) { hiddenEvents.remove(event) }

    /// Deletes an event on Google at once: the occurrence, or with
    /// `wholeSeries` the whole repeating event. Guests get Google's
    /// cancellation. Returns how to put it back, the same event with its
    /// guests and color, or nil if Google doesn't have it or won't delete it.
    func deleteNow(_ event: EventModel, wholeSeries: Bool) async -> (() async -> Bool)? {
        guard await ensureAvailable() else { return nil }
        do {
            let target: (calendarID: String, id: String)
            if let googleID = GoogleCalendarFormat.googleOnlyID(event.id) {
                guard let calendarID = await googleCalendarID(for: event.calendar) else { return nil }
                target = (calendarID, googleID)
            } else {
                guard let (calendarID, item) = try await retryingRateLimits({ try await self.find(event) }),
                      let id = item["id"] as? String else {
                    Self.log.notice("delete not sent, event not found on Google")
                    return nil
                }
                target = (calendarID, wholeSeries ? item["recurringEventId"] as? String ?? id : id)
            }
            let (calendarID, id) = target
            _ = try await retryingRateLimits {
                try await self.request("DELETE", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(id))?sendUpdates=all")
            }
            Self.log.notice("deleted on Google")
            let removed = forget(eventID: id)
            return { [weak self] in
                guard let self else { return false }
                // Back on screen at once; taken out again if Google won't.
                self.putBack(removed)
                guard await self.restore(id, in: calendarID) else {
                    self.forget(eventID: id)
                    return false
                }
                return true
            }
        } catch {
            Self.log.notice("couldn't delete event: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Takes back a delete made here: Google keeps deleted events for a
    /// while, and marking one confirmed again brings back the same event.
    private func restore(_ eventID: String, in calendarID: String) async -> Bool {
        do {
            _ = try await retryingRateLimits {
                try await self.request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(eventID))?sendUpdates=all",
                                       body: ["status": "confirmed"])
            }
            Self.log.notice("restored on Google")
            return true
        } catch {
            Self.log.notice("couldn't restore event: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Runs a request again after a wait when Google says requests came too
    /// fast, as moves do.
    private func retryingRateLimits<T>(_ work: () async throws -> T) async throws -> T {
        for attempt in 0..<Self.moveRetries {
            do {
                return try await work()
            } catch is RateLimited {
                try? await Task.sleep(for: .seconds(Self.backoff(attempt: attempt)))
            }
        }
        return try await work()
    }

    /// Saves an edit to an event only Google has so far: title, place,
    /// times, and notes when `sendsNotes`.
    func edit(_ event: EventModel, to edit: EventEdit, sendsNotes: Bool) async -> Bool {
        guard let googleID = GoogleCalendarFormat.googleOnlyID(event.id),
              await ensureAvailable(),
              let calendarID = await googleCalendarID(for: event.calendar) else { return false }
        do {
            _ = try await request("PATCH", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(googleID))",
                                  body: GoogleCalendarFormat.edited(edit, sendsNotes: sendsNotes,
                                                                    timeZone: event.timeZone ?? .current))
            return true
        } catch {
            Self.log.notice("couldn't save edit: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Deletes an event made here, for undo; guests get Google's cancellation.
    func delete(eventID: String, in calendarID: String) async -> Bool {
        do {
            _ = try await request("DELETE", "/calendars/\(Self.escaped(calendarID))/events/\(Self.escaped(eventID))?sendUpdates=all")
            return true
        } catch {
            Self.log.notice("couldn't delete event: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Reads the days shown straight from Google: event colors, each
    /// calendar's color, and the events themselves, so changes made
    /// elsewhere show before the Mac's own sync brings them in.
    func loadColors(from start: Date, to end: Date, calendars models: [CalendarModel]) async {
        liveRange = (start, end, models)
        let changesBefore = localChanges
        let isAvailable = await ensureAvailable()
        // The notch closed meanwhile, which stops every request: what came
        // back is only part of the calendar, so keep what was there.
        guard !Task.isCancelled else { return }
        guard isAvailable else {
            if !colors.isEmpty { colors = [:] }
            if !calendarColors.isEmpty { calendarColors = [:] }
            if !remoteEvents.isEmpty { remoteEvents = [:] }
            remoteRange = nil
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
                let read = try await allEvents(in: entry.id, from: start, to: end)
                found.merge(read.colors) { $1 }
                foundEvents[model.id] = read.events
            } catch {
                Self.log.notice("couldn't load events: \(String(describing: error), privacy: .public)")
            }
        }
        guard !Task.isCancelled else { return }
        // An event added or removed while this read was out: the next one has it.
        guard localChanges == changesBefore else { return }
        // Other days were asked for meanwhile: their own read lands.
        guard liveRange?.start == start, liveRange?.end == end else { return }
        if found != colors { colors = found }
        if foundCalendarColors != calendarColors { calendarColors = foundCalendarColors }
        if foundEvents != remoteEvents { remoteEvents = foundEvents }
        let readRange = DateInterval(start: start, end: max(start, end))
        if readRange != remoteRange { remoteRange = readRange }
    }

    /// Every event between two moments, page by page. The replies are read
    /// off the main thread: this runs while the notch opens, and a month of
    /// events takes long enough to hold up its animation.
    private func allEvents(in calendarID: String, from start: Date, to end: Date) async throws -> GoogleEventPage {
        var all = GoogleEventPage()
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
            let reply = try await data("GET", "/calendars/\(Self.escaped(calendarID))/events?\(query.percentEncodedQuery ?? "")")
            let page = await Task.detached(priority: .userInitiated) { GoogleEventPage(reply) }.value
            all.events += page.events
            all.colors.merge(page.colors) { $1 }
            pageToken = page.nextPageToken
        } while pageToken != nil
        return all
    }

    /// Re-reads the days last shown every few seconds, while the calendar
    /// is open. Counted, as the Mac's refresh is: on a quick close and reopen
    /// the new calendar starts before the old one stops.
    func startLiveReads() {
        liveReadHolders += 1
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
        liveReadHolders = max(0, liveReadHolders - 1)
        guard liveReadHolders == 0 else { return }
        liveTask?.cancel()
        liveTask = nil
    }

    // MARK: - Requests

    private static func escaped(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/@"))) ?? id
    }

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        let data = try await data(method, path, body: body)
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Google's reply as it came, once it's known to be a success.
    private func data(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
        guard let url = URL(string: Self.base + path) else { throw GoogleTasksError.server("Bad request.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(try await google.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let error = json["error"] as? [String: Any]
            let reason = (error?["errors"] as? [[String: Any]])?.first?["reason"] as? String
            // Google sends these as 403 or 429.
            if status == 429 || reason == "rateLimitExceeded" || reason == "userRateLimitExceeded" {
                throw RateLimited()
            }
            throw GoogleTasksError.server(error?["message"] as? String ?? "Google Calendar request failed.")
        }
        return data
    }

    /// Google's answer to requests coming too fast; fine to try again shortly.
    private struct RateLimited: Error {}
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
