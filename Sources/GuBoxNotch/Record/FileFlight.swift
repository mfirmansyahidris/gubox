import AppKit
import AVFoundation

/// A finished recording on its way to the file shelf: a small picture of it waits in the
/// screen's bottom corner, as a new screenshot does, and then flies into its place. Its
/// window lets clicks through, and is gone once the picture has landed.
@MainActor
final class FileFlight {
    private let window: NSPanel
    private let picture = CALayer()
    private nonisolated static let width: CGFloat = 220
    private nonisolated static let margin: CGFloat = 24

    /// The start of the recording, small.
    static func picture(of video: URL) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.maximumSize = CGSize(width: width * 2, height: width * 2)
        generator.appliesPreferredTrackTransform = true
        return try? await generator.image(at: .zero).image
    }

    init(_ image: CGImage, on screen: NSScreen) {
        window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(PresentController.toolbarLevel.rawValue + 1)
        window.animationBehavior = .none
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        window.contentView = view
        window.setFrame(screen.frame, display: false)

        let start = Self.start(for: CGSize(width: image.width, height: image.height), in: screen.frame.size)
        picture.contents = image
        picture.contentsGravity = .resizeAspectFill
        picture.frame = start
        picture.cornerRadius = 8
        picture.masksToBounds = true
        picture.borderWidth = 1
        picture.borderColor = NSColor(white: 1, alpha: 0.35).cgColor
        view.layer?.addSublayer(picture)
        window.orderFrontRegardless()

        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = start.midX + 60
        slide.duration = 0.3
        slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        picture.add(slide, forKey: nil)
        fade(from: 0, to: 1, duration: 0.2)
    }

    /// The bottom right corner of a screen of `size`, in the shape of the recording.
    nonisolated static func start(for image: CGSize, in size: CGSize) -> CGRect {
        let height = width * image.height / max(1, image.width)
        return CGRect(x: size.width - width - margin, y: margin, width: width, height: height)
    }

    /// The largest part of `place` in the shape of `image`, as the shelf shows it.
    nonisolated static func fit(_ image: CGSize, in place: CGRect) -> CGRect {
        let scale = min(place.width / max(1, image.width), place.height / max(1, image.height))
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: place.midX - size.width / 2, y: place.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Flies to `place`, in screen coordinates.
    func land(on place: NSRect) async {
        let target = Self.fit(picture.bounds.size, in: place.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY))
        let from = picture.position, to = CGPoint(x: target.midX, y: target.midY)
        // Up first and then across, so it arrives from below.
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(to: to, control: CGPoint(x: to.x + (from.x - to.x) * 0.35, y: from.y + (to.y - from.y) * 0.25))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        let shrink = CABasicAnimation(keyPath: "bounds.size")
        shrink.fromValue = picture.bounds.size
        shrink.toValue = target.size
        let round = CABasicAnimation(keyPath: "cornerRadius")
        round.fromValue = picture.cornerRadius
        round.toValue = 3
        let flight = CAAnimationGroup()
        flight.animations = [move, shrink, round]
        flight.duration = 0.55
        flight.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.2, 1)
        await withCheckedContinuation { landed in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { landed.resume() }
            picture.position = to
            picture.bounds.size = target.size
            picture.cornerRadius = 3
            picture.add(flight, forKey: nil)
            CATransaction.commit()
        }
    }

    /// Fades where it is, and takes its window with it.
    func vanish() {
        fade(from: 1, to: 0, duration: 0.2) { [window] in window.orderOut(nil) }
    }

    private func fade(from: Float, to: Float, duration: CFTimeInterval, then done: (@MainActor () -> Void)? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done?() } }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = duration
        picture.opacity = to
        picture.add(fade, forKey: "fade")
        CATransaction.commit()
    }
}
