import AppKit
import Testing
@testable import GuBoxNotch

@MainActor @Suite("Choosing what to record")
struct RecordPickerTests {
    private func info(_ id: Int, _ app: String, _ frame: CGRect, title: String = "", layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: 1, kCGWindowOwnerName as String: app, kCGWindowLayer as String: layer,
         kCGWindowAlpha as String: alpha, kCGWindowName as String: title, kCGWindowBounds as String: frame.dictionaryRepresentation as NSDictionary]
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

    @Test func windowsAreNamedByAppAndTitle() {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(PickableWindow(info(1, "Safari", frame, title: "guBOX"))?.name == "Safari: guBOX")
        #expect(PickableWindow(info(1, "Safari", frame))?.name == "Safari")
        #expect(PickableWindow(info(1, "Notes", frame, title: "Notes"))?.name == "Notes")
    }

    @Test func eachScreenGetsTheWindowsMostlyOnIt() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        let windows = [info(1, "Left", CGRect(x: 100, y: 100, width: 300, height: 200)),
                       info(2, "Between", CGRect(x: 900, y: 100, width: 400, height: 200)),
                       info(3, "Gone", CGRect(x: 100, y: 3000, width: 400, height: 200))].compactMap(PickableWindow.init)
        #expect(PickableWindow.split(windows, over: screens).map { $0.map(\.id) } == [[1], [2]])
    }

    @Test(arguments: [CGSize(width: 1800, height: 1169), CGSize(width: 1280, height: 720), CGSize(width: 1080, height: 1920)])
    func everyWindowFitsOnTheScreen(_ size: CGSize) {
        for count in 1...40 {
            let frames = WindowPickerView.frames(for: count, in: size)
            #expect(frames.count == count)
            for (index, frame) in frames.enumerated() {
                #expect(frame.width >= 80 && frame.minX >= 59 && frame.maxX <= size.width - 59)
                #expect(frame.minY >= 69 && frame.maxY <= size.height - 119)
                #expect(frames[(index + 1)...].allSatisfy { !$0.intersects(frame) })
            }
        }
        #expect(WindowPickerView.frames(for: 0, in: size).isEmpty)
    }

    @Test func aClickOnACardPicksItsWindow() throws {
        let windows = [info(1, "Safari", CGRect(x: 100, y: 100, width: 900, height: 600)),
                       info(2, "Notes", CGRect(x: 50, y: 50, width: 300, height: 700))].compactMap(PickableWindow.init)
        var picked: [CGWindowID] = []
        let view = WindowPickerView(windows, on: CGSize(width: 1800, height: 1169), scale: 2) {
            if case .window(let id) = $0 { picked.append(id) }
        }
        for card in view.cards {
            // The name and the picture are the card's too.
            #expect(view.hitTest(CGPoint(x: card.frame.midX, y: card.frame.maxY - 12)) === card)
            #expect(view.hitTest(CGPoint(x: card.frame.midX, y: card.frame.midY)) === card)
            card.sendAction(card.action, to: card.target)
        }
        #expect(picked == [1, 2])
        // In the shape of the window.
        #expect(view.cards.map { Double($0.pixels.width) / Double($0.pixels.height) }.map { ($0 * 10).rounded() / 10 } == [1.5, 0.4])
    }

    @Test func draggingMakesAnAreaFromTheTopLeft() throws {
        let screen = try #require(NSScreen.screens.first)
        let height = screen.frame.height
        let view = AreaPickerView(on: screen)
        // As a panel has it; it is never shown.
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = view
        var picked: CGRect?
        view.onPick = { picked = $0 }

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
