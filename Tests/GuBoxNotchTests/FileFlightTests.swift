import CoreGraphics
import Testing
@testable import GuBoxNotch

@Suite("Recording on its way to the shelf")
struct FileFlightTests {
    @Test func startsInTheCornerInItsOwnShape() {
        let start = FileFlight.start(for: CGSize(width: 440, height: 220), in: CGSize(width: 1512, height: 982))
        #expect(start.width == start.height * 2)
        #expect(start.maxX < 1512 && start.minX > 1512 / 2)
        #expect(start.minY > 0 && start.maxY < 982 / 2)
    }

    @Test func landsInTheMiddleOfItsPlace() {
        let place = CGRect(x: 100, y: 500, width: 56, height: 56)
        #expect(FileFlight.fit(CGSize(width: 224, height: 112), in: place) == CGRect(x: 100, y: 514, width: 56, height: 28))
        #expect(FileFlight.fit(CGSize(width: 112, height: 224), in: place) == CGRect(x: 114, y: 500, width: 28, height: 56))
    }
}
