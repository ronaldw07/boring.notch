import XCTest
@testable import boringNotch

/// Undo in the Calendar tab, against an in-memory calendar.
@MainActor
final class UndoTests: XCTestCase {
    private let nine = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * hour)
    private var two: Date { nine.addingTimeInterval(5 * hour) }

    private func open(_ events: [EventModel]) async -> (CalendarManager, FakeCalendar) {
        let calendar = FakeCalendar(events)
        let manager = CalendarManager(calendarService: calendar)
        await manager.load(from: nine, days: 1)
        return (manager, calendar)
    }

    func testUndoPutsAMovedEventBack() async {
        let event = makeEvent(start: nine, location: "Room 1", notes: "Bring laptop")
        let (manager, calendar) = await open([event])
        let moved = await manager.moveEvent(event, to: two, end: two.addingTimeInterval(hour))
        XCTAssertTrue(moved)
        XCTAssertEqual(manager.events.map(\.start), [two])

        await manager.undoLastChange()

        XCTAssertEqual(calendar.stored, [event])
        XCTAssertEqual(manager.events, [event])
        XCTAssertNil(manager.undoMessage)
    }

    func testChangesUndoNewestFirst() async {
        let event = makeEvent(start: nine)
        let (manager, _) = await open([event])
        _ = await manager.moveEvent(event, to: two, end: two.addingTimeInterval(hour))
        _ = await manager.createEvent(title: "Lunch", start: nine, end: two)
        XCTAssertEqual(manager.undoMessage, "Added Lunch")

        await manager.undoLastChange()
        XCTAssertEqual(manager.events.map(\.title), ["Standup"])
        XCTAssertEqual(manager.events.map(\.start), [two])

        await manager.undoLastChange()
        XCTAssertEqual(manager.events.map(\.start), [nine])
    }

    func testDeleteHidesAtOnceButWaitsUntilTheTabCloses() async {
        let event = makeEvent(start: nine)
        let (manager, calendar) = await open([event])
        _ = await manager.deleteEvent(event, scope: .thisEvent)
        XCTAssertTrue(manager.events.isEmpty)
        XCTAssertEqual(calendar.deleted, [])

        manager.closeUndoWindow()

        XCTAssertEqual(calendar.deleted, ["e1"])
        XCTAssertNil(manager.undoMessage)
    }

    func testUndoneDeleteIsNeverCarriedOut() async {
        let event = makeEvent(start: nine)
        let (manager, calendar) = await open([event])
        _ = await manager.deleteEvent(event, scope: .thisEvent)
        await manager.undoLastChange()
        manager.closeUndoWindow()
        XCTAssertEqual(manager.events, [event])
        XCTAssertEqual(calendar.deleted, [])
    }

    func testDeletingOneOccurrenceKeepsTheRestOfTheSeries() async {
        let series = [makeEvent(start: nine, repeats: true), makeEvent(start: two, repeats: true)]
        let (manager, calendar) = await open(series)
        _ = await manager.deleteEvent(series[0], scope: .thisEvent)
        XCTAssertEqual(manager.undoMessage, "Deleted Standup · this event")
        manager.closeUndoWindow()
        XCTAssertEqual(calendar.stored.map(\.start), [two])
    }

    func testReadOnlyCalendarRefusesChangesAndLeavesNothingToUndo() async {
        let event = makeEvent(start: nine)
        let (manager, calendar) = await open([event])
        calendar.isReadOnly = true
        let moved = await manager.moveEvent(event, to: two, end: two.addingTimeInterval(hour))
        let deleted = await manager.deleteEvent(event, scope: .thisEvent)
        XCTAssertFalse(moved || deleted)
        XCTAssertNil(manager.undoMessage)
        XCTAssertEqual(manager.events, [event])
    }

    func testDeleteGoogleRefusedIsDoneOnTheMac() async throws {
        let event = makeEvent(start: nine)
        let (manager, calendar) = await open([event])
        XCTAssertTrue(manager.deleteEvent(event, scope: .thisEvent, viaGoogle: { nil }, onUndo: {}))
        manager.closeUndoWindow()
        for _ in 0 ..< 100 where calendar.deleted.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(calendar.deleted, ["e1"])
    }

    func testUndoingAGoogleDeleteRestoresItInBothPlaces() async {
        let event = makeEvent(start: nine)
        let (manager, calendar) = await open([event])
        var restored = false, unhidden = false
        _ = manager.deleteEvent(event, scope: .thisEvent, viaGoogle: { { restored = true; return true } },
                                onUndo: { unhidden = true })
        await manager.undoLastChange()
        XCTAssertTrue(restored && unhidden)
        XCTAssertEqual(manager.events, [event])
        XCTAssertEqual(calendar.deleted, [])
    }
}
