import CoreGraphics
import Testing
@testable import GuBoxKit

@Suite("Where the notch is")
struct NotchGeometryTests {
    private let screen: CGFloat = 1512, camera: CGFloat = 185, width: CGFloat = 185

    private func offset(_ position: Double, camera: CGFloat? = 185, width: CGFloat = 185) -> CGFloat {
        NotchGeometry.offset(for: position, width: width, camera: camera, screen: screen)
    }

    @Test func inTheMiddleAtFirst() {
        #expect(IslandSettings().position == 0)
        #expect(offset(0) == 0)
        #expect(offset(0, camera: nil) == 0)
    }

    @Test func neverCoversAPartOfTheCamera() {
        for step in -100...100 {
            let offset = offset(Double(step) / 100)
            #expect(offset == 0 || abs(offset) >= (camera + width) / 2 + NotchGeometry.side)
            // On the screen, with its curved corners.
            #expect(abs(offset) + width / 2 + NotchGeometry.side <= screen / 2)
            // To the side that was asked for.
            #expect(offset == 0 || (offset < 0) == (step < 0))
        }
        #expect(offset(-1) == -651)
        #expect(offset(1) == 651)
    }

    @Test func goesAnywhereWithoutACamera() {
        #expect(offset(0.1, camera: nil) == 65)
        #expect(offset(-0.1, camera: nil) == -65)
    }

    @Test func staysWhereItIsWithoutRoomBesideTheCamera() {
        #expect(NotchGeometry.offset(for: 1, width: 400, camera: 185, screen: 800) == 0)
    }

    @Test func whatGrowsOutOfItStaysInSight() {
        let screen = CGRect(x: -1512, y: 0, width: 1512, height: 982)
        let camera = CGRect(x: -1512 + 663, y: 950, width: 185, height: 32)
        let left = CGRect(x: -1500, y: 950, width: 185, height: 32), right = CGRect(x: -640, y: 950, width: 185, height: 32)
        // An alert at the edge moves in; one near the camera moves away from it.
        let room = NotchGeometry.room(beside: left, on: screen, avoiding: camera)
        #expect(left.insetBy(dx: -130, dy: 0).moved(into: room).minX == -1500)
        let beside = CGRect(x: camera.minX - 197, y: 950, width: 185, height: 32)
        #expect(beside.insetBy(dx: -130, dy: 0).moved(into: room).maxX == camera.minX - NotchGeometry.side)
        let other = NotchGeometry.room(beside: right, on: screen, avoiding: camera)
        #expect(right.insetBy(dx: -130, dy: 0).moved(into: other).minX == camera.maxX + NotchGeometry.side)
        // What fits already does not move, and the open panel only minds the screen.
        #expect(left.offsetBy(dx: 200, dy: 0).insetBy(dx: -74, dy: 0).moved(into: room).midX == left.midX + 200)
        #expect(left.insetBy(dx: -287, dy: 0).moved(into: NotchGeometry.room(beside: left, on: screen)).minX == -1500)
    }

    @Test func positionIsKept() {
        let defaults = TestDefaults()
        var settings = IslandSettings()
        settings.position = -0.42
        settings.save(to: defaults)
        #expect(IslandSettings.load(from: defaults).position == -0.42)
        defaults.set(7.0, forKey: "settings.island.position")
        #expect(IslandSettings.load(from: defaults).position == 1)
    }
}
