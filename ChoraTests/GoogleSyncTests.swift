import XCTest
@testable import boringNotch

/// What's on screen when the Mac's copy and Google's copy disagree.
final class GoogleSyncTests: XCTestCase {
    private let nine = at(2026, 12, 17, 9)
    private let two = at(2026, 12, 17, 14)
    private let now = at(2026, 12, 17, 12)
    private var old: Date { now.addingTimeInterval(-hour) }

    private func merge(_ events: [EventModel], _ remote: [GoogleEventSnapshot],
                       readRange: DateInterval? = nil) -> [EventModel] {
        GoogleCalendarFormat.merged(events, with: ["work": remote], calendars: ["work": makeCalendar()],
                                    readRange: readRange, now: now)
    }

    private func held(_ event: EventModel, to start: Date) -> HeldMove {
        HeldMove(id: event.id, uid: event.externalID, from: event.start, start: start,
                 end: start.addingTimeInterval(hour), isRepeating: event.hasRecurrenceRules)
    }

    func testDroppedEventStaysPutWhileTheMacStillHasTheOldTime() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        XCTAssertEqual(GoogleCalendarFormat.holding([held(event, to: two)], in: [event]).map(\.start), [two])
    }

    func testDroppedEventIsNotShownTwiceWhenGoogleStillHasTheOldTime() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        let stale = makeEvent("google:g1", start: nine, uid: "uid-1")
        XCTAssertEqual(GoogleCalendarFormat.holding([held(event, to: two)], in: [event, stale]).map(\.start), [two])
    }

    func testMovingOneOccurrenceLeavesTheOthers() {
        let nextWeek = nine.addingTimeInterval(7 * 24 * hour)
        let series = [makeEvent(start: nine, repeats: true), makeEvent(start: nextWeek, repeats: true)]
        XCTAssertEqual(GoogleCalendarFormat.holding([held(series[0], to: two)], in: series).map(\.start), [two, nextWeek])
    }

    func testTheNewerCopyWins() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        let newer = makeRemote(start: two, updated: old.addingTimeInterval(60))
        let older = makeRemote(start: two, updated: old.addingTimeInterval(-60))
        XCTAssertEqual(merge([event], [newer]).map(\.start), [two])
        XCTAssertEqual(merge([event], [older]).map(\.start), [nine])
    }

    func testMatchedEventsAreNeverDuplicated() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        XCTAssertEqual(merge([event], [makeRemote(start: nine, updated: old)]).map(\.id), ["e1"])
    }

    func testEventDeletedOnGoogleGoesButANewOneIsKept() {
        let settled = makeEvent("settled", start: nine, uid: "uid-a", modified: old)
        let fresh = makeEvent("fresh", start: two, uid: "uid-b", modified: now.addingTimeInterval(-5))
        XCTAssertEqual(merge([settled, fresh], []).map(\.id), ["fresh"])
    }

    func testEventOutsideTheReadRangeIsKept() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        let tomorrow = DateInterval(start: at(2026, 12, 18), end: at(2026, 12, 19))
        XCTAssertEqual(merge([event], [], readRange: tomorrow).map(\.id), ["e1"])
    }

    func testCalendarThatFailedToReadIsLeftAlone() {
        let event = makeEvent(start: nine, uid: "uid-1", modified: old)
        let shown = GoogleCalendarFormat.merged([event], with: [:], calendars: ["work": makeCalendar()], now: now)
        XCTAssertEqual(shown, [event])
    }

    @MainActor
    func testWarnsOnlyAfterAMoveLandedAndWasPutBack() {
        var move = CalendarManager.WatchedMove(id: "e1", oldStart: nine, newStart: two, expires: now)
        let atOldTime = [makeEvent(start: nine)], atNewTime = [makeEvent(start: two)]
        XCTAssertFalse(CalendarManager.wasReverted(move, in: atOldTime))
        move.hasLanded = CalendarManager.hasLanded(move, in: atNewTime)
        XCTAssertTrue(CalendarManager.wasReverted(move, in: atOldTime))
        XCTAssertFalse(CalendarManager.wasReverted(move, in: atNewTime))
    }

    func testEditWithoutLoadedNotesNeverErasesThemOnGoogle() {
        let edit = EventEdit(makeEvent(start: nine))
        XCTAssertNil(GoogleCalendarFormat.edited(edit, sendsNotes: false)["description"])
        XCTAssertEqual(GoogleCalendarFormat.edited(edit, sendsNotes: true)["description"] as? String, "")
    }

    func testASplitSeriesIsNotPartOfTheOriginal() {
        XCTAssertTrue(GoogleCalendarFormat.isPart("abc_20261205T190000Z", of: "abc"))
        XCTAssertFalse(GoogleCalendarFormat.isPart("abc_R20261205T190000", of: "abc"))
        XCTAssertFalse(GoogleCalendarFormat.isPart("abcd", of: "abc"))
    }
}
