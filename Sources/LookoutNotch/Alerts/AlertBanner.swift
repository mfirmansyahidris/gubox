import AppKit
import LookoutKit

/// Shows a `NotchAlert` growing out of the notch: as a pill (an icon left of the camera,
/// text right of it) or a card below it, then goes back into the notch. A spring and the
/// same shape as the island: rounded bottom corners, curved top ones when they are on.
@MainActor
final class AlertBanner: NSPanel {
    var onClick: (() -> Void)?
    /// The Dismiss button was pressed.
    var onDismiss: (() -> Void)?
    /// Gone back into the notch.
    var onHidden: (() -> Void)?

    private let notch: NSRect
    private let style: NotchAlertStyle
    private let radius: CGFloat
    private let ear: CGFloat
    private let lightEdge: Bool
    private let fill = CAShapeLayer()
    private let edge = CAShapeLayer()
    private let content = NSView()
    private var hideWork: DispatchWorkItem?
    /// Added below the card's text for the Dismiss button.
    private var extra: CGFloat = 0
    private static let buttonRow: CGFloat = 38
    private(set) var isShowing = false

    /// Room round the shape inside the window, for its spring and the edge.
    private static let room: CGFloat = 24
    private static let wingMin: CGFloat = 56
    private static let wingMax: CGFloat = 130
    private static let cardHeight: CGFloat = 80

    /// `notch`: the closed notch in screen coordinates.
    init(notch: NSRect, style: NotchAlertStyle, color: NSColor, radius: CGFloat, ear: CGFloat, lightEdge: Bool) {
        self.notch = notch
        self.style = style
        self.radius = radius
        self.ear = ear
        self.lightEdge = lightEdge
        let width = notch.width + 2 * (Self.wingMax + Self.room + ear)
        let height = notch.height + Self.cardHeight + Self.buttonRow + Self.room
        let frame = NSRect(x: notch.midX - width / 2, y: notch.maxY - height, width: width, height: height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let root = ClickView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.onClick = { [weak self] in self?.clicked() }
        fill.fillColor = color.cgColor
        edge.fillColor = nil
        edge.lineWidth = 1.5
        edge.opacity = 0
        root.layer?.addSublayer(fill)
        root.layer?.addSublayer(edge)
        content.frame = root.bounds
        content.alphaValue = 0
        root.addSubview(content)
        contentView = root
        let closed = path(closedRect)
        fill.path = closed
        edge.path = closed
    }

    // MARK: Geometry, in the window's coordinates

    private var closedRect: NSRect {
        let bounds = contentView?.bounds ?? .zero
        return NSRect(x: bounds.midX - notch.width / 2, y: bounds.maxY - notch.height, width: notch.width, height: notch.height)
    }

    private func openRect(wing: CGFloat) -> NSRect {
        let closed = closedRect
        switch style {
        case .pill:
            return closed.insetBy(dx: -wing, dy: 0)
        case .card:
            let width = max(closed.width + 2 * LivePill.wing + 40, 300)
            let height = Self.cardHeight + extra
            return NSRect(x: closed.midX - width / 2, y: closed.maxY - closed.height - height,
                          width: width, height: closed.height + height)
        }
    }

    /// The island's outline: same elements whatever the size, so shapes morph smoothly.
    private func path(_ rect: NSRect) -> CGPath {
        let r = min(radius, rect.height, rect.width / 2)
        let e = IslandLight.earSize(ear, height: rect.height, radius: r)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX - e, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX + e, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - e), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - e))
        path.addQuadCurve(to: CGPoint(x: rect.minX - e, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }

    // MARK: Showing

    /// Shows `alert` for `seconds`, or until clicked when it is sticky. A new alert
    /// replaces the one showing.
    func show(_ alert: NotchAlert, seconds: Int) {
        hideWork?.cancel()
        extra = style == .card && alert.dismissible ? Self.buttonRow : 0
        let wing = layOut(alert)
        let target = path(openRect(wing: wing))
        edge.strokeColor = alert.tone.color.cgColor
        if !isVisible { orderFrontRegardless() }
        isShowing = true
        morph(to: target, spring: true)
        CATransaction.begin()
        edge.opacity = lightEdge ? 1 : 0
        CATransaction.commit()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            content.animator().alphaValue = 1
        }
        guard !alert.sticky else { return }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hide() } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: work)
    }

    /// Back into the notch, then gone.
    func hide(completion: (() -> Void)? = nil) {
        hideWork?.cancel()
        guard isShowing else { completion?(); return }
        isShowing = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            content.animator().alphaValue = 0
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isShowing else { return }
                self.edge.opacity = 0
                self.orderOut(nil)
                completion?()
                self.onHidden?()
            }
        }
        morph(to: path(closedRect), spring: false)
        CATransaction.commit()
    }

    private func clicked() {
        hide()
        onClick?()
    }

    @objc private func dismissPressed() {
        hide()
        onDismiss?()
    }

    private func dismissButton(compact: Bool, color: NSColor = .white) -> NSButton {
        let button: NSButton
        if compact {
            button = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L10n.Alerts.dismiss)!
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!, target: self, action: #selector(dismissPressed))
            button.isBordered = false
            button.contentTintColor = NSColor.white.withAlphaComponent(0.55)
        } else {
            button = HoverTextButton(title: L10n.Alerts.dismiss, color: color, target: self, action: #selector(dismissPressed))
        }
        button.toolTip = L10n.Alerts.dismiss
        return button
    }

    private func morph(to target: CGPath, spring: Bool) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for layer in [fill, edge] {
            let animation: CABasicAnimation
            if spring, !reduceMotion {
                let springAnimation = CASpringAnimation(keyPath: "path")
                springAnimation.stiffness = 300
                springAnimation.damping = 24
                springAnimation.duration = springAnimation.settlingDuration
                animation = springAnimation
            } else {
                animation = CABasicAnimation(keyPath: "path")
                animation.duration = reduceMotion ? 0.01 : 0.22
                animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
            }
            animation.fromValue = layer.presentation()?.path ?? layer.path
            animation.toValue = target
            layer.path = target
            layer.add(animation, forKey: "morph")
        }
    }

    // MARK: Content

    /// Puts the alert's icon and text in place; returns the pill's wing width.
    private func layOut(_ alert: NotchAlert) -> CGFloat {
        content.subviews.forEach { $0.removeFromSuperview() }
        let closed = closedRect
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: alert.symbol, accessibilityDescription: alert.title)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
        icon.contentTintColor = alert.tone.color
        icon.imageScaling = .scaleProportionallyUpOrDown

        switch style {
        case .pill:
            let text = NSTextField(labelWithString: alert.pillText)
            text.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            text.textColor = .white
            text.lineBreakMode = .byTruncatingTail
            // Room on the right for the Dismiss button.
            let button = alert.dismissible ? dismissButton(compact: true) : nil
            let buttonRoom: CGFloat = button == nil ? 0 : 22
            let textWidth = min(ceil(text.intrinsicContentSize.width) + 4, Self.wingMax - 20 - buttonRoom)
            let wing = min(max(textWidth + 22 + buttonRoom, Self.wingMin), Self.wingMax)
            let middle = closed.midY
            icon.frame = NSRect(x: closed.minX - wing + 14, y: middle - 9, width: 18, height: 18)
            text.frame = NSRect(x: closed.maxX + 8, y: middle - 8, width: textWidth, height: 16)
            content.addSubview(icon)
            content.addSubview(text)
            if let button {
                button.frame = NSRect(x: closed.maxX + wing - 26, y: middle - 9, width: 18, height: 18)
                content.addSubview(button)
            }
            return wing
        case .card:
            let rect = openRect(wing: 0)
            let title = NSTextField(labelWithString: "\(alert.title) · \(alert.value)")
            title.font = .systemFont(ofSize: 13, weight: .semibold)
            title.textColor = .white
            let detail = NSTextField(labelWithString: alert.detail)
            detail.font = .systemFont(ofSize: 12)
            detail.textColor = NSColor.white.withAlphaComponent(0.6)
            for field in [title, detail] { field.lineBreakMode = .byTruncatingTail }
            // Stacked on the camera's centre line: the icon, the title with the value,
            // then the detail.
            let width = rect.width - 32
            for field in [title, detail] { field.alignment = .center }
            // One tight block, right under the camera.
            let top = rect.maxY - closedRect.height
            icon.frame = NSRect(x: rect.midX - 10, y: top - 20, width: 20, height: 20)
            title.frame = NSRect(x: rect.midX - width / 2, y: top - 39, width: width, height: 16)
            detail.frame = NSRect(x: rect.midX - width / 2, y: top - 57, width: width, height: 15)
            content.addSubview(icon)
            content.addSubview(title)
            content.addSubview(detail)
            if alert.dismissible {
                let button = dismissButton(compact: false, color: alert.tone.color)
                let size = button.intrinsicContentSize
                button.frame = NSRect(x: rect.midX - size.width / 2, y: top - 69 - size.height, width: size.width, height: size.height)
                content.addSubview(button)
            }
            return 0
        }
    }
}

/// Text in the alert's colour; a soft fill of that colour shows under the pointer.
private final class HoverTextButton: NSButton {
    private let color: NSColor
    private var tracking: NSTrackingArea?

    init(title: String, color: NSColor, target: AnyObject, action: Selector) {
        self.color = color
        super.init(frame: .zero)
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 11
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        let text = attributedTitle.size()
        return NSSize(width: ceil(text.width) + 28, height: 22)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = color.withAlphaComponent(0.2).cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
}

/// Takes clicks on the shape only: the clear room round it lets them through.
private final class ClickView: NSView {
    var onClick: (() -> Void)?
    override func mouseUp(with event: NSEvent) { onClick?() }
}
