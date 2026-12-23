import XCTest
@testable import boringNotch

/// The calendar's event list is kept between redraws, so everything it's made
/// from has to bring in a new one when it changes.
final class ShownEventsTests: XCTestCase {
    private let day = at(2026, 12, 17)
    private let nine = at(2026, 12, 17, 9)
    private let now = at(2026, 12, 17, 12)
    private var old: Date { now.addingTimeInterval(-24 * hour) }

    private var event: EventModel { makeEvent(start: nine, uid: "uid-1", modified: old) }

    private func source(_ events: [EventModel]) -> ShownEvents.Source {
        ShownEvents.Source(macEvents: events, calendars: [makeCalendar()], days: [day], minute: now, calendar: utc)
    }

    /// Shows `before`, changes it, and gives what the same cache shows after.
    private func after(_ before: ShownEvents.Source, _ change: (inout ShownEvents.Source) -> Void) -> ShownEvents {
        let cache = ShownEventsCache()
        _ = cache.shown(for: before)
        var changed = before
        change(&changed)
        return cache.shown(for: changed)
    }

    private func task(_ title: String = "Essay") -> GoogleTask {
        GoogleTask(id: "t1", listID: "l", title: title, isCompleted: false, due: day,
                   link: URL(string: "https://tasks.google.com/task/abc"))
    }

    func testAnEditOnTheMacShows() {
        let shown = after(source([event])) { $0.macEvents = [makeEvent(title: "Renamed", start: nine)] }
        XCTAssertEqual(shown.events.map(\.title), ["Renamed"])
    }

    func testAnEditOnGoogleShows() {
        let shown = after(source([event])) {
            $0.remoteEvents = ["work": [makeRemote(title: "Renamed", start: nine, updated: now)]]
        }
        XCTAssertEqual(shown.events.map(\.title), ["Renamed"])
    }

    func testADropShowsAtItsNewTime() {
        let two = at(2026, 12, 17, 14)
        let shown = after(source([event])) {
            $0.heldMoves = [HeldMove(id: "e1", uid: "uid-1", from: nine, start: two,
                                     end: two.addingTimeInterval(hour), isRepeating: false)]
        }
        XCTAssertEqual(shown.events.map(\.start), [two])
    }

    func testColorsSetOnGoogleShow() {
        let one = after(source([event])) { $0.colors = [GoogleCalendarFormat.key(uid: "uid-1", start: nine): .tomato] }
        XCTAssertEqual(one.events.first?.calendar.color, GoogleEventColor.tomato.color)
        let whole = after(source([event])) { $0.calendarColors = ["work": .systemPink] }
        XCTAssertEqual(whole.events.first?.calendar.color, .systemPink)
    }

    func testADeleteOnGoogleHidesTheEvent() {
        let shown = after(source([event])) { $0.hiddenEvents = [HiddenGoogleEvent(uid: "uid-1", start: nil)] }
        XCTAssertTrue(shown.events.isEmpty)
    }

    func testAnEventGoogleNeverGotGoesOnceSettled() {
        var before = source([makeEvent(start: nine, uid: "uid-1", modified: now)])
        before.remoteEvents = ["work": []]
        XCTAssertEqual(ShownEvents(before).events.count, 1)
        let shown = after(before) { $0.minute = now.addingTimeInterval(3 * minute) }
        XCTAssertTrue(shown.events.isEmpty)
    }

    func testAnotherDayShowsItsOwnEvents() {
        let tomorrow = makeEvent("e2", title: "Tomorrow", start: nine.addingTimeInterval(24 * hour))
        let shown = after(source([event, tomorrow])) { $0.days = [at(2026, 12, 18)] }
        XCTAssertEqual(shown.events.map(\.title), ["Tomorrow"])
    }

    func testHideAllDayEventsApplies() {
        let shown = after(source([makeEvent(start: day, length: 24 * hour, isAllDay: true)])) { $0.hidesAllDayEvents = true }
        XCTAssertTrue(shown.events.isEmpty)
    }

    func testATimedTasksCopyIsOnlyShownAsTheTask() {
        let copy = makeEvent(title: "Essay", start: nine, notes: "https://tasks.google.com/task/abc")
        let shown = after(source([copy])) { $0.tasks = [self.task()] }
        XCTAssertEqual(shown.taskCopies["t1"], copy)
        XCTAssertTrue(shown.events.isEmpty)
    }

    func testNothingChangedKeepsTheSameResult() {
        let cache = ShownEventsCache()
        XCTAssertEqual(cache.shown(for: source([event])).events, cache.shown(for: source([event])).events)
    }

    // MARK: - Reading Google's reply

    func testAPageOfEventsIsRead() {
        let reply = Data("""
        {"nextPageToken": "more", "items": [
          {"id": "a", "iCalUID": "ua", "summary": "Lab", "colorId": "11", "updated": "2026-12-16T08:00:00.123Z",
           "start": {"dateTime": "2026-12-17T09:00:00Z"}, "end": {"dateTime": "2026-12-17T10:00:00Z"}},
          {"id": "b", "iCalUID": "ub", "summary": "Break", "start": {"date": "2026-12-18"}, "end": {"date": "2026-12-20"}},
          {"id": "c", "iCalUID": "uc", "status": "cancelled",
           "start": {"dateTime": "2026-12-17T09:00:00Z"}, "end": {"dateTime": "2026-12-17T10:00:00Z"}}
        ]}
        """.utf8)
        let page = GoogleEventPage(reply, calendar: utc)
        XCTAssertEqual(page.events.map(\.id), ["a", "b"])
        XCTAssertEqual(page.events.first?.start, nine)
        XCTAssertEqual(page.events.first?.updated?.timeIntervalSince(at(2026, 12, 16, 8)) ?? 0, 0.123, accuracy: 0.001)
        XCTAssertEqual(page.events.last?.start, at(2026, 12, 18))
        XCTAssertEqual(page.events.last?.end, at(2026, 12, 20).addingTimeInterval(-1))
        XCTAssertEqual(page.colors, [GoogleCalendarFormat.key(uid: "ua", start: nine): .tomato])
        XCTAssertEqual(page.nextPageToken, "more")
    }
}
