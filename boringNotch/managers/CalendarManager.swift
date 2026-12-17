//
//  CalendarManager.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 08/09/24.
//

import AppKit
import Defaults
import EventKit
import SwiftUI

// MARK: - CalendarManager

@MainActor
class CalendarManager: ObservableObject {
    static let shared = CalendarManager()

    @Published var currentWeekStartDate: Date
    /// How many days from `currentWeekStartDate` are loaded: one for a day,
    /// seven for a week, a month's grid for a month.
    private var loadedDayCount = 1
    /// The span whose events are in `events` now: set once a fetch lands.
    private var fetchedRange: (start: Date, end: Date)?
    @Published var events: [EventModel] = []
    @Published var allCalendars: [CalendarModel] = []
    @Published var eventCalendars: [CalendarModel] = []
    @Published var reminderLists: [CalendarModel] = []
    @Published var selectedCalendarIDs: Set<String> = []
    @Published var calendarAuthorizationStatus: EKAuthorizationStatus = .notDetermined
    @Published var reminderAuthorizationStatus: EKAuthorizationStatus = .notDetermined
    private var selectedCalendars: [CalendarModel] = []
    /// The calendars whose events are shown.
    var shownCalendars: [CalendarModel] { selectedCalendars }
    private let calendarService: any CalendarServiceProviding

    private var eventStoreChangedObserver: NSObjectProtocol?

    /// How often the open notch asks macOS to pull from Google and re-reads.
    private static let liveRefreshInterval: Duration = .seconds(3)
    /// Each calendar view on screen holds one, so the loop runs only while
    /// at least one is visible — nothing polls with the notch closed.
    private var liveRefreshHolders = 0
    private var liveRefreshTask: Task<Void, Never>?

    // MARK: Undo

    /// A change made in the Calendar tab that can still be taken back.
    private enum Change {
        /// Moved, resized or edited; holds what it was before, and which
        /// occurrences the change covered so undo covers the same ones.
        case changed(ChangedOccurrence, previous: EventEdit, scope: EventScope)
        /// Hidden from view, deleted from the calendar when the window closes.
        case deleted(PendingDeletion)
        /// Added by typing; undo deletes it again.
        case created(id: String, start: Date)
        /// Made on Google rather than in the Mac's calendar: how to take it
        /// back, and anything left to do once it can't be (a waiting delete).
        case google(undo: () async -> Bool, finish: (() async -> Void)?)
        /// Hidden and deleted on Google at once. `sent` hands back how to put
        /// it back there, or nil if Google didn't take it, and then the Mac
        /// deletes it when the window closes, as for `deleted`.
        case deletedOnGoogle(PendingDeletion, sent: Task<(() async -> Bool)?, Never>, onUndo: () -> Void)
        /// Saved together, so undone together.
        indirect case both(Change, Change)
    }

    /// What the newest change did, e.g. "Moved to 4:00 PM", shown with an
    /// Undo button; nil when there's nothing to take back. Changes stay
    /// undoable, newest first, for as long as the Calendar tab stays open.
    @Published private(set) var undoMessage: String?
    /// Shown briefly when an undo, or a change sent to Google, didn't go through.
    @Published private(set) var problem: String?
    private var undoStack: [(change: Change, message: String)] = []
    /// Deletes that aren't done yet; their events stay off the timeline.
    private var hiddenDeletions: [PendingDeletion] = []
    /// What each waiting delete took off the screen, by its token.
    private var hiddenEvents: [UUID: [EventModel]] = [:]
    /// Deleted on Google: off the timeline until the Mac's own sync takes
    /// its copy out.
    private var goneOnGoogle: [PendingDeletion] = []
    /// Deletes Google didn't take, by token: the Mac carries them out instead.
    private var notOnGoogle: Set<UUID> = []
    private var problemReset: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?
    private static let problemDisplay: Duration = .seconds(3)
    private static let syncWarningDisplay: Duration = .seconds(10)
    /// How long after a move Chora keeps checking that it stuck.
    private static let revertWatchWindow: TimeInterval = 90
    /// Moves just made, watched for the calendar's own sync putting them back.
    private var watchedMoves: [WatchedMove] = []
    static let syncRevertMessage = "Not saving: re-add account in Internet Accounts"
    static let syncRevertDetail = "Your Mac's calendar account isn't saving changes: a move you made was put back by its sync. Open System Settings › Internet Accounts and sign in to the account again. With Google connected in Chora's Settings, moves are also sent straight to Google."

    /// The whole message behind a short one in the header, for when it's clicked.
    static func detail(for problem: String) -> String {
        problem == syncRevertMessage ? syncRevertDetail : problem
    }

    struct WatchedMove: Equatable {
        let id: String
        let oldStart: Date
        let newStart: Date
        let expires: Date
        /// Seen at its new time at least once. A read that started before
        /// the save can still show the old time; only a jump back after
        /// this counts.
        var hasLanded = false
    }

    static func hasLanded(_ move: WatchedMove, in events: [EventModel]) -> Bool {
        events.contains { $0.id == move.id && $0.start == move.newStart }
    }

    /// True when the event, once seen at its new time, is back at its old
    /// time and gone from the new one: the account's sync threw it away.
    static func wasReverted(_ move: WatchedMove, in events: [EventModel]) -> Bool {
        guard move.hasLanded else { return false }
        let times = events.filter { $0.id == move.id }.map(\.start)
        return times.contains(move.oldStart) && !times.contains(move.newStart)
    }

    /// The app uses `shared`; tests pass a stand-in so they never touch real calendars.
    init(calendarService: any CalendarServiceProviding = CalendarService()) {
        self.calendarService = calendarService
        self.currentWeekStartDate = CalendarManager.startOfDay(Date())
        setupEventStoreChangedObserver()
        // Deletes still waiting on the undo window happen before Chora quits
        // (including an update relaunch), so a delete is never lost.
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUndoWindow(isQuitting: true) }
        }
        Task {
            await reloadCalendarAndReminderLists()
        }
    }

    deinit {
        if let observer = eventStoreChangedObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = terminateObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func setupEventStoreChangedObserver() {
        eventStoreChangedObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.reloadCalendarAndReminderLists()
                // The notification means the store's contents changed, not
                // just which calendars exist. Without this the events on
                // screen stay stale until something else happens to refetch.
                await self.updateEvents()
            }
        }
    }

    @MainActor
    func reloadCalendarAndReminderLists() async {
        let all = await calendarService.calendars()
        self.eventCalendars = all.filter { !$0.isReminder }
        self.reminderLists = all.filter { $0.isReminder }
        self.allCalendars = all // for legacy compatibility, can be removed if not needed
        editableCalendarIDs = calendarService.editableEventCalendarIDs
        updateSelectedCalendars()
    }

    func checkCalendarAuthorization() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        DispatchQueue.main.async {
            print("📅 Current calendar authorization status: \(status)")
            self.calendarAuthorizationStatus = status
        }

        switch status {
        case .notDetermined:
            guard let granted = try? await calendarService.requestAccess(to: .event) else {
                self.calendarAuthorizationStatus = .notDetermined
                return
            }
            self.calendarAuthorizationStatus = granted ? .fullAccess : .denied
            if granted {
                await reloadCalendarAndReminderLists()
                events = visible(await calendarService.events(
                    from: currentWeekStartDate,
                    to: loadedEnd,
                    calendars: selectedCalendars.map { $0.id }))
            }
        case .restricted, .denied:
            NSLog("Calendar access denied or restricted")
        case .fullAccess:
            NSLog("Full access")
            await reloadCalendarAndReminderLists()
            events = visible(await calendarService.events(
                from: currentWeekStartDate,
                to: loadedEnd,
                calendars: selectedCalendars.map { $0.id }))
        case .writeOnly:
            NSLog("Write only")
        @unknown default:
            print("Unknown authorization status")
        }
    }
    
    /// Run each time the Calendar tab opens. Asks for access while macOS
    /// still will (it shows its popup only until answered once); after a
    /// denial the popup can't come back, so point at System Settings instead.
    func requestAccessForTab() async {
        await checkCalendarAuthorization()
        let status = EKEventStore.authorizationStatus(for: .event)
        guard status == .denied || status == .restricted else { return }

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Calendar Access Required"
        alert.informativeText = "Allow Chora to read your calendars in System Settings to see your events."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }

        NSApp.setActivationPolicy(.accessory)
        NSApp.deactivate()
    }

    func checkReminderAuthorization() async {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        DispatchQueue.main.async {
            print("📅 Current reminder authorization status: \(status)")
            self.reminderAuthorizationStatus = status
        }

        switch status {
        case .notDetermined:
            guard let granted = try? await calendarService.requestAccess(to: .reminder) else {
                self.reminderAuthorizationStatus = .notDetermined
                return
            }
            self.reminderAuthorizationStatus = granted ? .fullAccess : .denied
            if granted {
                await reloadCalendarAndReminderLists()
            }
        case .restricted, .denied:
            NSLog("Reminder access denied or restricted")
        case .fullAccess:
            NSLog("Full access")
            await reloadCalendarAndReminderLists()
        case .writeOnly:
            NSLog("Write only")
        @unknown default:
            print("Unknown authorization status")
        }
    }
        

    func updateSelectedCalendars() {
        // Populate selectedCalendarIDs based on Defaults calendar selection state
        switch Defaults[.calendarSelectionState] {
        case .all:
            selectedCalendarIDs = Set(allCalendars.map { $0.id })
        case .selected(let identifiers):
            selectedCalendarIDs = identifiers
        }

        // Update the local calendar objects that correspond to the selected ids
        selectedCalendars = allCalendars.filter { selectedCalendarIDs.contains($0.id) }
    }

    func getCalendarSelected(_ calendar: CalendarModel) -> Bool {
        return selectedCalendarIDs.contains(calendar.id)
    }

    func setCalendarSelected(_ calendar: CalendarModel, isSelected: Bool) async {
        var selectionState = Defaults[.calendarSelectionState]

        switch selectionState {
        case .all:
            if !isSelected {
                let identifiers = Set(allCalendars.map { $0.id }).subtracting([calendar.id])
                selectionState = .selected(identifiers)
            }

        case .selected(var identifiers):
            if isSelected {
                identifiers.insert(calendar.id)
            } else {
                identifiers.remove(calendar.id)
            }

            selectionState =
                identifiers.isEmpty
                ? .all : identifiers.count == allCalendars.count ? .all : .selected(identifiers)  // if empty, select all
        }

        Defaults[.calendarSelectionState] = selectionState
        updateSelectedCalendars()
        await updateEvents()
    }

    static func startOfDay(_ date: Date) -> Date {
        return Calendar.current.startOfDay(for: date)
    }

    func beginLiveRefresh() {
        liveRefreshHolders += 1
        guard liveRefreshTask == nil else { return }
        liveRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.calendarService.pullRemoteChanges()
                await self.updateEvents()
                try? await Task.sleep(for: Self.liveRefreshInterval)
            }
        }
    }

    func endLiveRefresh() {
        liveRefreshHolders = max(0, liveRefreshHolders - 1)
        guard liveRefreshHolders == 0 else { return }
        liveRefreshTask?.cancel()
        liveRefreshTask = nil
    }

    /// Moves or resizes an event, then reloads so the screen shows what the
    /// calendar actually holds.
    func moveEvent(_ event: EventModel, to start: Date, end: Date, scope: EventScope = .thisEvent,
                   alsoUndo: (() async -> Bool)? = nil) async -> Bool {
        var edit = EventEdit(event)
        edit.start = start
        edit.end = end
        return await updateEvent(event, edit: edit, scope: scope, alsoUndo: alsoUndo)
    }

    /// The calendar a typed event goes into, for the preview line.
    var newEventCalendarTitle: String? { calendarService.newEventCalendarTitle }

    /// Where a new event goes unless another calendar is picked.
    var newEventCalendarID: String? { calendarService.newEventCalendarID }

    /// Whether the event's calendar takes changes: holidays, subscriptions
    /// and calendars shared read-only don't.
    func canChange(_ event: EventModel) -> Bool {
        editableCalendarIDs.contains(event.calendar.id)
    }
    /// Read with the calendar list, so drawing each block doesn't ask macOS.
    private var editableCalendarIDs: Set<String> = []

    /// The event calendars a new event can go into.
    var editableEventCalendars: [CalendarModel] {
        let editable = calendarService.editableEventCalendarIDs
        return eventCalendars.filter { editable.contains($0.id) }
    }

    /// Adds an event made in the Calendar tab, with undo. Empty location or
    /// notes are left off.
    func createEvent(title: String, start: Date, end: Date,
                     calendarID: String? = nil, location: String? = nil, notes: String? = nil,
                     repeats: EventRepeat = .never, reminderMinutes: Int? = nil) async -> Bool {
        let location = location?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = await calendarService.createEvent(
            title: title, start: start, end: end, calendarID: calendarID,
            location: location?.isEmpty == false ? location : nil,
            notes: notes?.isEmpty == false ? notes : nil,
            repeats: repeats,
            reminderMinutes: reminderMinutes,
            isAllDay: false
        ) else { return false }
        remember(.created(id: id, start: start), message: "Added \(title)")
        await updateEvents()
        return true
    }

    /// A one-off copy at the same time in the same calendar, with undo.
    /// Returns the copy, so its details can open in place of the original's.
    func duplicateEvent(_ event: EventModel) async -> EventModel? {
        guard let id = await calendarService.createEvent(
            title: event.title, start: event.start, end: event.end, calendarID: event.calendar.id,
            location: event.location, notes: event.notes,
            repeats: .never, reminderMinutes: nil, isAllDay: event.isAllDay
        ) else { return nil }
        remember(.created(id: id, start: event.start), message: "Duplicated \(event.title)")
        await updateEvents()
        return events.first { $0.id == id }
    }

    /// A one-off event from a copied one, with undo.
    func pasteEvent(_ copied: CopiedEvent, start: Date, end: Date) async -> Bool {
        guard let id = await calendarService.createEvent(
            // A copy from a read-only calendar goes into the default one.
            title: copied.title, start: start, end: end,
            calendarID: calendarService.editableEventCalendarIDs.contains(copied.calendarID) ? copied.calendarID : nil,
            location: copied.location, notes: copied.notes,
            repeats: .never, reminderMinutes: nil, isAllDay: copied.isAllDay
        ) else { return false }
        remember(.created(id: id, start: start), message: "Pasted \(copied.title)")
        await updateEvents()
        return true
    }

    /// Saves an edit from the details box or a drag, with undo. `alsoUndo`
    /// takes back what was changed on Google in the same save.
    func updateEvent(_ event: EventModel, edit: EventEdit, scope: EventScope,
                     alsoUndo: (() async -> Bool)? = nil) async -> Bool {
        let previous = EventEdit(event)
        let changed = await calendarService.updateEvent(id: event.id, originalStart: event.start, edit: edit, scope: scope)
        if let changed {
            let message = edit.differsOnlyInTime(from: previous)
                ? Self.describeMove(from: (previous.start, previous.end), to: (edit.start, edit.end))
                : "Edited \(edit.title)"
            let change = Change.changed(changed, previous: previous, scope: scope)
            // Undone second-first: the Mac's calendar goes back before Google is asked.
            remember(alsoUndo.map { .both(.google(undo: $0, finish: nil), change) } ?? change, message: message)
            if edit.start != previous.start {
                watchedMoves.removeAll { $0.id == changed.id }
                watchedMoves.append(WatchedMove(id: changed.id, oldStart: previous.start, newStart: edit.start,
                                                expires: Date().addingTimeInterval(Self.revertWatchWindow)))
            }
        }
        await updateEvents()
        return changed != nil
    }

    /// Takes the event off the timeline at once, but only deletes it from
    /// the calendar when the tab closes, so undo just cancels it.
    /// Re-creating a deleted event instead would lose its guests, its link
    /// to an invite, and its place in a repeating series.
    func deleteEvent(_ event: EventModel, scope: EventScope) async -> Bool {
        // Checked now, so a read-only calendar still says so on the spot
        // rather than the event quietly coming back eight seconds later.
        guard calendarService.canEdit(id: event.id, originalStart: event.start) else { return false }
        remember(.deleted(hide(event, scope: scope)), message: Self.deleteMessage(event, scope: scope))
        return true
    }

    /// Like `deleteEvent`, but `send` deletes it on Google at once and hands
    /// back how to put it back. If Google doesn't take it, the Mac deletes it
    /// when the tab closes, as `deleteEvent` does. `onUndo` runs as an undo
    /// brings it back.
    func deleteEvent(_ event: EventModel, scope: EventScope,
                     viaGoogle send: @escaping () async -> (() async -> Bool)?,
                     onUndo: @escaping () -> Void) -> Bool {
        guard calendarService.canEdit(id: event.id, originalStart: event.start) else { return false }
        let pending = hide(event, scope: scope)
        let sent = Task { await send() }
        Task {
            if await sent.value == nil { notOnGoogle.insert(pending.token) }
        }
        remember(.deletedOnGoogle(pending, sent: sent, onUndo: onUndo), message: Self.deleteMessage(event, scope: scope))
        return true
    }

    /// Takes the occurrences a delete covers off the timeline.
    private func hide(_ event: EventModel, scope: EventScope) -> PendingDeletion {
        let pending = PendingDeletion(token: UUID(), id: event.id, originalStart: event.start, scope: scope)
        hiddenDeletions.append(pending)
        // Kept so an undo can put them back on screen at once.
        hiddenEvents[pending.token] = events.filter { pending.covers(id: $0.id, start: $0.start) }
        events = visible(events)
        return pending
    }

    private static func deleteMessage(_ event: EventModel, scope: EventScope) -> String {
        "Deleted \(event.title)\(scopeNote(scope, repeats: event.hasRecurrenceRules))"
    }

    /// " · this event", " · this and following", " · all events"; nothing for a one-off.
    private static func scopeNote(_ scope: EventScope, repeats: Bool) -> String {
        guard repeats else { return "" }
        switch scope {
        case .thisEvent: return " · this event"
        case .thisAndFollowing: return " · this and following"
        case .allEvents: return " · all events"
        }
    }

    /// A change made on Google (an answer, a color, a task), with how to
    /// take it back. `finish` runs once undo is no longer possible.
    func rememberGoogleChange(_ message: String, undo: @escaping () async -> Bool,
                              finish: (() async -> Void)? = nil) {
        remember(.google(undo: undo, finish: finish), message: message)
    }

    /// Takes back the newest change.
    func undoLastChange() async {
        guard let change = undoStack.popLast()?.change else { return }
        undoMessage = undoStack.last?.message
        watchedMoves.removeAll()
        await undo(change)
        await updateEvents()
    }

    private func undo(_ change: Change) async {
        switch change {
        case .changed(let occurrence, let previous, let scope):
            let restored = await calendarService.updateEvent(id: occurrence.id, originalStart: occurrence.start, edit: previous, scope: scope)
            if restored == nil { showProblem(Self.undoFailedMessage) }
        case .deleted(let pending):
            hiddenDeletions.removeAll { $0.token == pending.token }
            // Back on screen this instant; the refresh after only confirms it.
            if let restored = hiddenEvents.removeValue(forKey: pending.token) {
                events = (events + restored.filter { r in !events.contains { $0.id == r.id && $0.start == r.start } })
                    .sorted { $0.start < $1.start }
            }
        case .created(let id, let start):
            // From the first occurrence on: the whole series, if it repeats.
            let removed = calendarService.deleteEventNow(id: id, originalStart: start, scope: .thisAndFollowing)
            if !removed { showProblem(Self.undoFailedMessage) }
        case .google(let undo, _):
            // Google can take a while; the undo bar doesn't wait on it.
            Task {
                if !(await undo()) { showProblem(Self.undoFailedMessage) }
            }
        case .deletedOnGoogle(let pending, let sent, let onUndo):
            let restore = await sent.value
            notOnGoogle.remove(pending.token)
            await undo(.deleted(pending))
            onUndo()
            if let restore, !(await restore()) {
                // Still deleted on Google: hidden again until the Mac's copy goes.
                goneOnGoogle.append(pending)
                events = visible(events)
                showProblem(Self.undoFailedMessage)
            }
        case .both(let first, let second):
            await undo(second)
            await undo(first)
        }
    }

    private static let undoFailedMessage = "Couldn't undo that"
    private static let deleteFailedMessage = "Couldn't delete that event"

    /// The single changes inside one, in the order they were made.
    private static func parts(of change: Change) -> [Change] {
        if case .both(let first, let second) = change { return parts(of: first) + parts(of: second) }
        return [change]
    }

    /// Ends the chance to undo: waiting deletes are carried out now and the
    /// list clears. Runs when the Calendar tab closes (leaving the tab or
    /// closing the notch) or Chora quits.
    func closeUndoWindow(isQuitting: Bool = false) {
        let changes = undoStack.flatMap { Self.parts(of: $0.change) }
        let viaGoogle = changes.compactMap { change -> (PendingDeletion, Task<(() async -> Bool)?, Never>, () -> Void)? in
            if case .deletedOnGoogle(let deletion, let sent, let onUndo) = change { return (deletion, sent, onUndo) }
            return nil
        }
        // Deleted on the Mac now: plain deletes, ones Google didn't take, and,
        // when Chora is quitting and can't wait for Google's answer, the rest
        // too (the Mac deleting one Google already has is harmless). `keep`
        // brings back what was hidden on Google's side if the Mac can't.
        let macNow = { (token: UUID) in isQuitting || self.notOnGoogle.contains(token) }
        let pending: [(deletion: PendingDeletion, keep: (() -> Void)?)] = changes.compactMap { change in
            if case .deleted(let deletion) = change { return (deletion, nil) }
            return nil
        } + viaGoogle.filter { macNow($0.0.token) }.map { ($0.0, $0.2) }
        // The others stay hidden until the Mac's copy goes; one Google is
        // still answering is deleted on the Mac if Google turns it down.
        for (deletion, sent, keep) in viaGoogle where !macNow(deletion.token) {
            goneOnGoogle.append(deletion)
            Task {
                guard await sent.value == nil else { return }
                goneOnGoogle.removeAll { $0.token == deletion.token }
                if !calendarService.deleteEventNow(id: deletion.id, originalStart: deletion.originalStart, scope: deletion.scope) {
                    keep()
                    showProblem(Self.deleteFailedMessage)
                }
                await updateEvents()
            }
        }
        notOnGoogle.removeAll()
        let finishes = changes.compactMap { change -> (() async -> Void)? in
            if case .google(_, let finish) = change { return finish }
            return nil
        }
        if !finishes.isEmpty {
            Task { for finish in finishes { await finish() } }
        }
        undoStack.removeAll()
        undoMessage = nil
        for (deletion, keep) in pending where !calendarService.deleteEventNow(
            id: deletion.id, originalStart: deletion.originalStart, scope: deletion.scope
        ) {
            NSLog("CalendarManager: a delete couldn't be carried out; the event stays")
            // Only for one hidden on Google's side too: a plain delete that
            // fails is usually one already gone elsewhere.
            if let keep {
                keep()
                showProblem(Self.deleteFailedMessage)
            }
        }
        // Deletes from an earlier close may still be waiting on Google, and
        // their fallback won't run once Chora is gone: the Mac deletes them now.
        if isQuitting {
            for deletion in goneOnGoogle {
                _ = calendarService.deleteEventNow(id: deletion.id, originalStart: deletion.originalStart, scope: deletion.scope)
            }
        }
        hiddenDeletions.removeAll()
        hiddenEvents.removeAll()
        guard !pending.isEmpty else { return }
        Task { await updateEvents() }
    }

    private func remember(_ change: Change, message: String) {
        undoStack.append((change, message))
        undoMessage = message
    }

    /// "Moved to 4:00 PM" when the length stayed the same (a drag), else
    /// "Now 3:30 – 5:30 PM" (a resize).
    static func describeMove(from old: (start: Date, end: Date), to new: (start: Date, end: Date)) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        let sameLength = abs(new.end.timeIntervalSince(new.start) - old.end.timeIntervalSince(old.start)) < 1
        if sameLength {
            return "Moved to \(new.start.formatted(time))"
        }
        return "Now \(new.start.formatted(time)) – \(new.end.formatted(time))"
    }

    /// Says briefly that something didn't go through.
    func showProblem(_ message: String, for duration: Duration = problemDisplay) {
        problem = message
        problemReset?.cancel()
        problemReset = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.problem = nil
        }
    }

    /// Everything except occurrences a waiting delete is about to take, and
    /// ones deleted on Google the Mac still has.
    private func visible(_ list: [EventModel]) -> [EventModel] {
        let hidden = hiddenDeletions + goneOnGoogle
        guard !hidden.isEmpty else { return list }
        return list.filter { event in
            !hidden.contains { $0.covers(id: event.id, start: event.start) }
        }
    }

    func updateCurrentDate(_ date: Date) async {
        await load(from: date, days: 1)
    }

    /// Loads `days` days starting at `start`, for the week and month views.
    func load(from start: Date, days: Int) async {
        currentWeekStartDate = Calendar.current.startOfDay(for: start)
        loadedDayCount = max(1, days)
        await updateEvents()
    }

    /// Events in the shown calendars between two moments, for the heads-up.
    func events(from start: Date, to end: Date) async -> [EventModel] {
        if allCalendars.isEmpty {
            await reloadCalendarAndReminderLists()
        }
        return visible(await calendarService.events(from: start, to: end, calendars: selectedCalendars.map(\.id)))
    }

    /// Events from a year back to a year ahead in the shown calendars, for
    /// search. Fetched once per search, then filtered as you type.
    func searchableEvents() async -> [EventModel] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let from = calendar.date(byAdding: .year, value: -1, to: today),
              let to = calendar.date(byAdding: .year, value: 1, to: today) else { return [] }
        return visible(await calendarService.events(from: from, to: to, calendars: selectedCalendars.map(\.id)))
    }

    /// Whether `days` are all loaded already, so they can show at once.
    func hasLoaded(_ days: [Date]) -> Bool {
        guard let fetchedRange else { return false }
        return CalendarGrid.covers(days, from: fetchedRange.start, to: fetchedRange.end)
    }

    private var loadedEnd: Date {
        Calendar.current.date(byAdding: .day, value: loadedDayCount, to: currentWeekStartDate)!
    }

    private func updateEvents() async {
        // The calendar list loads asynchronously from init and can still be
        // in flight the first time this runs (e.g. the view appearing
        // before it resolves) — fetching against an empty list silently
        // returns no events. The old periodic poll used to paper over this
        // by retrying a few seconds later; fixing the actual race instead.
        if allCalendars.isEmpty {
            await reloadCalendarAndReminderLists()
        }
        let calendarIDs = selectedCalendars.map { $0.id }
        let (start, end) = (currentWeekStartDate, loadedEnd)
        let eventsResult = await calendarService.events(from: start, to: end, calendars: calendarIDs)
        // A newer range was asked for while this was out: its own fetch lands.
        guard start == currentWeekStartDate, end == loadedEnd else { return }
        // The Mac's own sync has taken these out: nothing left to hide.
        goneOnGoogle.removeAll { !calendarService.canEdit(id: $0.id, originalStart: $0.originalStart) }
        let shown = visible(eventsResult)
        if shown != events {
            events = shown
        }
        fetchedRange = (start, end)
        checkWatchedMoves(against: eventsResult)
    }

    /// For a move Google already has: the Mac's copy catches up on its next
    /// sync, so a moment at the old time there isn't a failure.
    func stopWatchingMove(id: String) {
        watchedMoves.removeAll { $0.id == id }
    }

    private func checkWatchedMoves(against fetched: [EventModel]) {
        let now = Date()
        watchedMoves = watchedMoves
            .filter { $0.expires > now }
            .map { move in
                var updated = move
                updated.hasLanded = move.hasLanded || Self.hasLanded(move, in: fetched)
                return updated
            }
        guard let reverted = watchedMoves.first(where: { Self.wasReverted($0, in: fetched) }) else { return }
        watchedMoves.removeAll { $0 == reverted }
        showProblem(Self.syncRevertMessage, for: Self.syncWarningDisplay)
    }
    
    func setReminderCompleted(reminderID: String, completed: Bool) async {
        await calendarService.setReminderCompleted(reminderID: reminderID, completed: completed)
        // Refresh events after updating
        events = visible(await calendarService.events(
            from: currentWeekStartDate,
            to: loadedEnd,
            calendars: selectedCalendars.map { $0.id }))
    }
}
