import AppKit
import GuBoxKit
import Testing
@testable import GuBoxNotch

@MainActor @Suite("A notch away from the camera")
struct MovedNotchTests {
    private let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
    private let camera = NSRect(x: 663, y: 950, width: 185, height: 32)

    @Test func presentToolsSplitAtTheCameraOrClearOfIt() {
        let room = NotchGeometry.room(beside: camera, on: screen)
        // Not moved: round the camera, or as wide as the notch was made.
        #expect(PresentToolbar.split(notch: camera, camera: camera, room: room) == (camera.midX, 185))
        #expect(PresentToolbar.split(notch: camera.insetBy(dx: -20, dy: 0), camera: camera, room: room).gap == 225)
        for x in stride(from: 12.0, through: 1315, by: 1) {
            let notch = NSRect(x: x, y: 950, width: 185, height: 32)
            let (middle, gap) = PresentToolbar.split(notch: notch, camera: camera, room: room)
            let half = gap / 2 + 234
            #expect(middle - half >= 0 && middle + half <= screen.width)
            // No tool is under the camera.
            #expect(middle == camera.midX || abs(middle - camera.midX) >= half + camera.width / 2)
        }
        #expect(PresentToolbar.split(notch: camera, camera: nil, room: room) == (camera.midX, 12))
    }

    @Test func tabIconsStayClearOfTheCamera() {
        let left: [IslandTabKind] = [.terminal, .note, .shelf, .snippets], right: [IslandTabKind] = [.clipboard, .features]
        for x in stride(from: -200.0, through: 800, by: 7) {
            let camera = NSRect(x: x, y: 0, width: 185, height: 32)
            let band = TabIconBand(frame: NSRect(x: 0, y: 0, width: 760, height: 32), left: left, right: right, camera: camera)
            let icons = band.subviews.compactMap { $0 as? NSButton }.map(\.frame).sorted { $0.minX < $1.minX }
            #expect(icons.count == 6)
            #expect(icons.allSatisfy { !$0.intersects(camera) && $0.minX >= 0 && $0.maxX <= 760 })
            #expect(zip(icons, icons.dropFirst()).allSatisfy { $0.maxX < $1.minX })
        }
        // As before when the notch is at the camera.
        let band = TabIconBand(frame: NSRect(x: 0, y: 0, width: 760, height: 32), left: left, right: right)
        #expect(band.subviews.compactMap { $0 as? NSButton }.map(\.frame.minX) == [18, 52, 86, 120, 718, 684])
    }
}
