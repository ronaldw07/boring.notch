import SwiftUI
import XCTest
@testable import boringNotch

/// Draws the app's own views, with made-up events, to PNGs in $CHORA_SHOTS.
@MainActor
final class RenderTests: XCTestCase {
    private let month = local(17, 12)

    /// A December 2026 time on this Mac's clock, as the views show it.
    private static func local(_ day: Int, _ hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    /// Some views look for the app's windows as they appear.
    override func setUp() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
    }

    private func draw(_ name: String, size: CGSize, _ view: some View) throws {
        guard let folder = ProcessInfo.processInfo.environment["CHORA_SHOTS"] else { throw XCTSkip("CHORA_SHOTS not set") }
        // A real window, off screen: ImageRenderer leaves scroll views blank.
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(.black).environment(\.colorScheme, .dark))
        window.orderFrontRegardless()
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(Self.capture(window), "couldn't capture \(name)"))
        XCTAssertGreaterThan(brightShare(of: image), 0.005, "\(name) came out blank")
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    /// This window alone, as macOS draws it: drawing its layers instead gets
    /// glass backgrounds, and colors on them, wrong. Looked up by name because
    /// the SDK hides the function, though macOS still has it.
    private static func capture(_ window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let everyImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(everyImage, "CGWindowListCreateImage") else { return nil }
        let options = CGWindowListOption.optionIncludingWindow.rawValue
        let imageOptions = CGWindowImageOption.boundsIgnoreFraming.rawValue
        return unsafeBitCast(symbol, to: Capture.self)(.null, options, UInt32(window.windowNumber), imageOptions)?
            .takeRetainedValue()
    }

    /// How much of the image is clearly lighter than the black background.
    private func brightShare(of image: NSBitmapImageRep) -> Double {
        var bright = 0, total = 0
        for x in stride(from: 0, to: image.pixelsWide, by: 3) {
            for y in stride(from: 0, to: image.pixelsHigh, by: 3) {
                total += 1
                if (image.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.4 { bright += 1 }
            }
        }
        return Double(bright) / Double(total)
    }

    func testMonth() throws {
        let events = [
            makeEvent("a", title: "Design review", start: Self.local(17, 9)),
            makeEvent("b", title: "Gym", start: Self.local(17, 12), calendar: makeCalendar("home", color: .systemGreen)),
            makeEvent("c", title: "Dinner with a very long title", start: Self.local(17, 19)),
            makeEvent("d", title: "Flight", start: Self.local(22, 9), calendar: makeCalendar("trip", color: .systemOrange)),
        ]
        try draw("month", size: CGSize(width: 640, height: 420), CalendarMonthView(
            days: CalendarGrid.month(containing: month), month: month, events: events, tasks: [], weather: [:],
            onOpenDay: { _ in }, onToggleTask: { _ in }, onOpenTask: { _ in }, onHoverDay: { _, _ in }
        ).padding(12))
    }

    func testEventDetails() throws {
        let event = makeEvent(title: "Design review", start: Self.local(17, 9), repeats: true,
                              location: "Room 204", notes: "Agenda: https://example.com")
        try draw("event-details", size: CGSize(width: 464, height: 170), EventDetailsCard(
            event: event, calendars: [makeCalendar()], onClose: {}, onOpen: {}, onDelete: { _ in true },
            onEdit: { _, _, _ in true }, onDuplicate: { true }
        ).padding(12))
    }

    /// Undo has to stay clickable over an open card, clear of its buttons.
    /// The gray block stands in for the calendar's strip.
    func testUndoOverDetails() throws {
        let event = makeEvent(title: "Design review", start: Self.local(17, 9), location: "Room 204")
        let strip = Color(white: 0.2).frame(height: 96)
            .anchorPreference(key: UndoToastArea.self, value: .bounds) { $0 }
        try draw("undo-over-details", size: CGSize(width: 640, height: 156), VStack(spacing: 6) {
            Color.clear.frame(height: 22)
            strip
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay {
            ZStack {
                Color.black.opacity(0.55)
                EventDetailsCard(event: event, calendars: [makeCalendar()], onClose: {}, onOpen: {},
                                 onDelete: { _ in true }, onEdit: { _, _, _ in true }, onDuplicate: { true })
            }
        }
        .overlayPreferenceValue(UndoToastArea.self) { area in
            UndoToastLayer(area: area, isInside: false) {
                UndoToast(message: "Moved Design review", onUndo: {}, onDismiss: {})
            }
        })
    }
}
