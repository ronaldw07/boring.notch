import XCTest
@testable import boringNotch

/// Editing, copying and repeating events.
final class EventRulesTests: XCTestCase {
    private let nine = at(2026, 12, 17, 9)

    func testMovingTheStartKeepsTheLength() {
        let edit = EventEdit(makeEvent(start: nine, length: 90 * minute)).movingStart(to: at(2026, 12, 17, 23))
        XCTAssertEqual(edit.end.timeIntervalSince(edit.start), 90 * minute)
    }

    func testTheEndNeverComesBeforeTheStart() {
        let edit = EventEdit(makeEvent(start: nine)).movingEnd(to: at(2026, 12, 17, 7))
        XCTAssertEqual(edit.end, nine.addingTimeInterval(EventEdit.minimumLength))
    }

    func testMovingTheDayKeepsTheClockTimeAcrossDaylightSaving() {
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let before = pacific.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 9))!
        let after = pacific.date(from: DateComponents(year: 2026, month: 11, day: 2))!
        let edit = EventEdit(makeEvent(start: before)).movingDay(to: after, calendar: pacific)
        XCTAssertEqual(pacific.dateComponents([.month, .day, .hour], from: edit.start),
                       DateComponents(month: 11, day: 2, hour: 9))
    }

    func testAllDayCoversWholeDaysAndAMidnightEndAddsNoDay() {
        let edit = EventEdit(makeEvent(start: at(2026, 12, 17, 22), length: 2 * hour)).settingAllDay(true, calendar: utc)
        XCTAssertEqual(edit.start, at(2026, 12, 17))
        XCTAssertEqual(edit.end, at(2026, 12, 18))
    }

    func testPasteKeepsTimeAndLengthOrUsesTheSlot() {
        let copied = CopiedEvent(makeEvent(start: at(2026, 12, 17, 9, 10), length: 45 * minute), calendar: utc)
        let sameTime = copied.pasteTimes(on: at(2026, 12, 20), slot: nil, snap: 15 * minute, calendar: utc)
        let inSlot = copied.pasteTimes(on: at(2026, 12, 20), slot: 13 * hour + 14 * minute, snap: 15 * minute, calendar: utc)
        XCTAssertEqual(sameTime.start, at(2026, 12, 20, 9, 10))
        XCTAssertEqual(inSlot.start, at(2026, 12, 20, 13))
        XCTAssertEqual(inSlot.end.timeIntervalSince(inSlot.start), 45 * minute)
    }

    func testCustomRepeatRuleForGoogle() {
        let custom = CustomRepeat(interval: 2, unit: .week, weekdays: [5, 3], end: .on(at(2026, 12, 31)))
        XCTAssertEqual(custom.rrule(calendar: utc), "RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,TH;UNTIL=20261231T235959Z")
    }

    func testOnlySafeLinksOpen() throws {
        for text in ["file:///etc/passwd", "shortcuts://run", "smb://host/share"] {
            XCTAssertFalse(EventLink.isAllowed(try XCTUnwrap(URL(string: text))), text)
        }
        XCTAssertEqual(EventLink.secured(try XCTUnwrap(URL(string: "http://meet.google.com/a")))?.scheme, "https")
    }
}
