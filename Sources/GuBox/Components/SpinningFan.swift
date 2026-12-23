import AppKit
import GuBoxKit
import SwiftUI

/// Fan blades that turn. Core Animation turns them, so this app does no work per frame.
struct SpinningFan: NSViewRepresentable {
    /// 0 stands still.
    let turnsPerSecond: Double

    func makeNSView(context: Context) -> FanBladesView { FanBladesView() }

    func updateNSView(_ view: FanBladesView, context: Context) {
        view.turn(context.environment.accessibilityReduceMotion ? 0 : turnsPerSecond)
    }
}

final class FanBladesView: NSView {
    private let blades = CALayer()
    private let shape = CALayer()
    private var turnsPerSecond = 0.0
    private static let key = "turn"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        blades.mask = shape
        layer?.addSublayer(blades)
        setAccessibilityHidden(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    /// Also runs when the appearance changes, which changes the color.
    override func updateLayer() {
        blades.backgroundColor = PaletteColor.temperature.cgColor
    }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blades.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        blades.position = CGPoint(x: bounds.midX, y: bounds.midY)
        shape.frame = blades.bounds
        shape.contentsGravity = .resizeAspect
        shape.contentsScale = scale
        let symbol = NSImage(systemSymbolName: "fanblades.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: side * 0.8, weight: .regular))
        shape.contents = symbol?.layerContents(forContentsScale: scale)
        CATransaction.commit()
    }

    func turn(_ speed: Double) {
        // Small changes are not worth starting the turn again for.
        guard abs(speed - turnsPerSecond) > 0.05 || (speed == 0) != (turnsPerSecond == 0) else { return }
        turnsPerSecond = speed
        // Goes on, or stops, from where the blades are now.
        let angle = (blades.presentation() ?? blades).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blades.removeAnimation(forKey: Self.key)
        blades.setValue(angle, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        guard speed > 0 else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = angle
        turn.toValue = angle - 2 * .pi
        turn.duration = 1 / speed
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        turn.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        blades.add(turn, forKey: Self.key)
    }
}
