import AppKit
import Testing
@testable import GuBoxNotch

@MainActor @Suite("Choosing what to record")
struct RecordPickerTests {
    private func info(_ id: Int, _ app: String, _ frame: CGRect, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerName as String: app, kCGWindowLayer as String: layer,
         kCGWindowAlpha as String: alpha, kCGWindowBounds as String: frame.dictionaryRepresentation as NSDictionary]
    }

    @Test func onlyAppWindowsCanBeRecorded() {
        let frame = CGRect(x: 10, y: 20, width: 800, height: 600)
        #expect(PickableWindow(info(7, "Safari", frame)) == PickableWindow(info(7, "Safari", frame)))
        #expect(PickableWindow(info(7, "Safari", frame))?.frame == frame)
        #expect(PickableWindow(info(7, "Dock", frame, layer: 20)) == nil)
        #expect(PickableWindow(info(7, "Hidden", frame, alpha: 0)) == nil)
        #expect(PickableWindow(info(7, "Tiny", CGRect(x: 0, y: 0, width: 800, height: 20))) == nil)
    }

    @Test func videoSizesAreEven() {
        #expect(RecordTarget.pixels(of: CGSize(width: 641, height: 399), scale: 2) == (1282, 798))
        #expect(RecordTarget.pixels(of: CGSize(width: 641, height: 399), scale: 1) == (640, 398))
    }

    @Test func theFrontWindowUnderThePointerIsPicked() throws {
        let screen = try #require(NSScreen.screens.first)
        let view = RecordPickerView(source: .window, screen: screen)
        let windows = [info(1, "Front", CGRect(x: 100, y: 100, width: 300, height: 200)),
                       info(2, "Behind", CGRect(x: 50, y: 50, width: 600, height: 400))].compactMap(PickableWindow.init)
        view.choose(from: windows, at: CGPoint(x: 150, y: 150))
        #expect(view.chosen?.id == 1 && view.box == windows[0].frame)
        view.choose(from: windows, at: CGPoint(x: 60, y: 60))
        #expect(view.chosen?.id == 2)
        view.choose(from: windows, at: CGPoint(x: 5, y: 5))
        #expect(view.chosen == nil && view.box == nil)
    }

    @Test func draggingMakesAnAreaFromTheTopLeft() throws {
        let screen = try #require(NSScreen.screens.first)
        let height = screen.frame.height
        let view = RecordPickerView(source: .area, screen: screen)
        // As a panel has it; it is never shown.
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = view
        var picked: CGRect?
        view.onPick = { if case .area(let area, _) = $0 { picked = area } }

        // Up and to the left, from (500, 400) to (200, 150) from the top left corner.
        drag(view, window, from: CGPoint(x: 500, y: height - 400), to: CGPoint(x: 200, y: height - 150))
        let area = CGRect(x: 200, y: 150, width: 300, height: 250)
        #expect(view.box == area)
        // A click, and an area too small to record, leave it.
        drag(view, window, from: CGPoint(x: 700, y: 300), to: CGPoint(x: 700, y: 300))
        drag(view, window, from: CGPoint(x: 700, y: 300), to: CGPoint(x: 720, y: 330))
        #expect(view.box == area)
        let button = try #require(view.subviews.compactMap { $0 as? RecordButton }.first)
        button.sendAction(button.action, to: button.target)
        #expect(picked == area)
        // Past the edge: up to it.
        drag(view, window, from: CGPoint(x: 100, y: 100), to: CGPoint(x: -50, y: -50))
        #expect(view.box == CGRect(x: 0, y: height - 100, width: 100, height: 100))
    }

    private func drag(_ view: NSView, _ window: NSWindow, from start: CGPoint, to end: CGPoint) {
        func event(_ type: NSEvent.EventType, _ place: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, start))
        if start != end { view.mouseDragged(with: event(.leftMouseDragged, end)) }
        view.mouseUp(with: event(.leftMouseUp, end))
    }
}
