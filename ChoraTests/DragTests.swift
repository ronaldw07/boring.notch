import XCTest
@testable import boringNotch

/// Dragging and resizing blocks on the day timeline.
final class DragTests: XCTestCase {
    private let day = 24 * hour

    private func drag(_ start: TimeInterval, _ end: TimeInterval, _ mode: DayTimelineLayout.DragMode,
                      by delta: TimeInterval) -> (start: TimeInterval, end: TimeInterval) {
        DayTimelineLayout.adjusted(start: start, end: end, mode: mode, delta: delta, dayLength: day)
    }

    func testMoveKeepsLengthAndStaysInTheDayForAnyDistance() {
        for delta in stride(from: -30 * hour, through: 30 * hour, by: 7 * minute) {
            let moved = drag(9 * hour, 10.5 * hour, .move, by: delta)
            XCTAssertEqual(moved.end - moved.start, 1.5 * hour)
            XCTAssertGreaterThanOrEqual(moved.start, 0)
            XCTAssertLessThanOrEqual(moved.end, day)
        }
    }

    func testMoveStepsByQuarterHoursFromAnOddStart() {
        let moved = drag(9 * hour + 5 * minute, 10 * hour, .move, by: 22 * minute)
        XCTAssertEqual(moved.start, 9 * hour + 20 * minute)
    }

    func testASmallNudgeDoesNotMoveTheEvent() {
        XCTAssertEqual(drag(9 * hour, 10 * hour, .move, by: 7 * minute).start, 9 * hour)
    }

    func testResizeNeverCollapsesInvertsOrMovesTheStart() {
        for delta in stride(from: -30 * hour, through: 30 * hour, by: 7 * minute) {
            let resized = drag(9 * hour, 10 * hour, .resizeEnd, by: delta)
            XCTAssertEqual(resized.start, 9 * hour)
            XCTAssertGreaterThanOrEqual(resized.end, 9 * hour + DayTimelineLayout.snap)
            XCTAssertLessThanOrEqual(resized.end, day)
        }
    }

    func testOverlappingEventsNeverShareAColumn() {
        let start = at(2026, 12, 17)
        let events = (0 ..< 12).map { index in
            makeEvent("e\(index)", start: start.addingTimeInterval(Double(index * 37 % 300) * minute + 8 * hour),
                      length: Double(20 + index * 13) * minute)
        }
        let placed = DayTimelineLayout.columns(events, dayStart: start, dayLength: day, footprint: 15 * minute)
        XCTAssertEqual(placed.count, events.count)
        for (index, first) in placed.enumerated() {
            XCTAssertLessThan(first.lane, first.columns)
            for second in placed[(index + 1)...] where first.start < second.end && second.start < first.end {
                XCTAssertNotEqual(first.lane, second.lane, "\(first.id) covers \(second.id)")
            }
        }
    }

    func testEventEndingAtMidnightIsNotOnTheNextDay() {
        let event = makeEvent(start: at(2026, 12, 16, 23), length: hour)
        XCTAssertTrue(DayTimelineLayout.place([event], dayStart: at(2026, 12, 17), dayLength: day).isEmpty)
    }

    func testNotchResizeSnapsToNormalAndStopsAtTheLimit() {
        XCTAssertEqual(NotchResize.extra(start: 0, dragged: 11, maximum: 200), 0)
        XCTAssertEqual(NotchResize.extra(start: 0, dragged: 12, maximum: 200), 12)
        XCTAssertEqual(NotchResize.extra(start: 100, dragged: 500, maximum: 200), 200)
        XCTAssertEqual(NotchResize.extra(start: 100, dragged: -500, maximum: 200), 0)
        XCTAssertEqual(NotchResize.extra(start: 0, dragged: 50, maximum: -10), 0)
    }
}
