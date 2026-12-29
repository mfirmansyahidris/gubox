import AppKit
import GuBoxKit

/// Shows a `NotchAlert` growing out of the notch: as a pill (an icon left of the camera,
/// text right of it) or a card below it, then goes back into the notch. A spring and the
/// same shape as the island: rounded bottom corners, curved top ones when they are on.
@MainActor
final class AlertBanner: NSPanel {
    var onClick: (() -> Void)?
    /// The Dismiss button was pressed.
    var onDismiss: (() -> Void)?
    /// The alert's own button was pressed.
    var onButton: (() -> Void)?
    /// One of a question's buttons was pressed.
    var onChoice: ((Int) -> Void)?
    /// Gone back into the notch.
    var onHidden: (() -> Void)?

    private let notch: NSRect
    /// Where the open shape can be, from left to right.
    private let room: ClosedRange<CGFloat>
    private let usualStyle: NotchAlertStyle
    private var style: NotchAlertStyle
    private let radius: CGFloat
    private let ear: CGFloat
    private let lightEdge: Bool
    private let fill = CAShapeLayer()
    private let edge = CAShapeLayer()
    private let content = NSView()
    private var hideWork: DispatchWorkItem?
    /// Added below the card's text for the Dismiss button.
    private var extra: CGFloat = 0
    /// A question's buttons can need more than the usual width.
    private var cardWidth: CGFloat = 0
    /// A click outside its buttons does nothing, so that no answer is lost.
    private(set) var isQuestion = false
    var isCard: Bool { style == .card }
    private static let buttonRow: CGFloat = 38
    private static let titleLine: CGFloat = 16
    private(set) var isShowing = false
    /// The alert showing stays until it is clicked or dismissed.
    private(set) var isWaiting = false

    /// Room round the shape inside the window, for its spring and the edge.
    private static let margin: CGFloat = 24
    private static let wingMin: CGFloat = 56
    private static let wingMax: CGFloat = 130
    private static let cardHeight: CGFloat = 80

    /// `notch`: the closed notch in screen coordinates. `room`: where the alert can be.
    init(notch: NSRect, room: ClosedRange<CGFloat>, style: NotchAlertStyle, color: NSColor, radius: CGFloat, ear: CGFloat, lightEdge: Bool) {
        self.notch = notch
        self.room = room
        usualStyle = style
        self.style = style
        self.radius = radius
        self.ear = ear
        self.lightEdge = lightEdge
        // The notch, and the alert at its widest.
        let widest = notch.union(notch.insetBy(dx: -Self.wingMax, dy: 0).moved(into: room)).insetBy(dx: -Self.margin - ear, dy: 0)
        let height = notch.height + Self.cardHeight + Self.titleLine + Self.buttonRow + Self.margin
        let frame = NSRect(x: widest.minX, y: notch.maxY - height, width: widest.width, height: height)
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
        return NSRect(x: notch.minX - frame.minX, y: bounds.maxY - notch.height, width: notch.width, height: notch.height)
    }

    private func openRect(wing: CGFloat) -> NSRect {
        let closed = closedRect
        let room = room.lowerBound - frame.minX...room.upperBound - frame.minX
        switch style {
        case .pill:
            return closed.insetBy(dx: -wing, dy: 0).moved(into: room)
        case .card:
            let width = max(usualCardWidth, cardWidth)
            let height = Self.cardHeight + extra
            return NSRect(x: closed.midX - width / 2, y: closed.maxY - closed.height - height,
                          width: width, height: closed.height + height).moved(into: room)
        }
    }

    private var usualCardWidth: CGFloat { max(closedRect.width + 2 * LivePill.wing + 40, 300) }

    private func path(_ rect: NSRect) -> CGPath { NotchOutline.path(rect, radius: radius, ear: ear) }

    // MARK: Showing

    /// Shows `alert` for `seconds`, or until clicked when it is sticky. A new alert
    /// replaces the one showing.
    func show(_ alert: NotchAlert, seconds: Int) {
        hideWork?.cancel()
        style = alert.needsCard ? .card : usualStyle
        isQuestion = !alert.choices.isEmpty
        extra = style == .card && alert.dismissible ? Self.buttonRow : 0
        let choices = choiceButtons(alert)
        let widest = min(contentView!.bounds.width - 2 * Self.margin, room.upperBound - room.lowerBound)
        cardWidth = min(Self.rowWidth(choices) + 32, widest)
        if alert.isFromAgent, titleField(alert).intrinsicContentSize.width > max(usualCardWidth, cardWidth) - 32 {
            extra += Self.titleLine
        }
        let wing = layOut(alert, choices: choices)
        let target = path(openRect(wing: wing))
        edge.strokeColor = alert.tone.color.cgColor
        if !isVisible { orderFrontRegardless() }
        isShowing = true
        isWaiting = alert.sticky
        fill.removeAnimation(forKey: "vanish")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.opacity = 1
        CATransaction.commit()
        Self.morph([fill, edge], to: target, spring: true)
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
        isWaiting = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            content.animator().alphaValue = 0
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isShowing else { return }
                self.edge.opacity = 0
                completion?()
                // The timer is back before the alert goes, unless another alert came meanwhile.
                self.onHidden?()
                Self.vanish(self.fill, in: self.closedRect, ear: self.ear, while: { [weak self] in self?.isShowing == false }) {
                    [weak self] in self?.orderOut(nil)
                }
            }
        }
        Self.morph([fill, edge], to: path(closedRect), spring: false)
        CATransaction.commit()
    }

    private func clicked() {
        guard !isQuestion else { return }
        hide()
        onClick?()
    }

    @objc private func dismissPressed() {
        hide()
        onDismiss?()
    }

    @objc private func buttonPressed() {
        hide()
        onButton?()
    }

    @objc private func choicePressed(_ sender: NSButton) {
        let choice = sender.tag
        hide()
        onChoice?(choice)
    }

    private func choiceButtons(_ alert: NotchAlert) -> [NSButton] {
        alert.choices.enumerated().map { index, title in
            let button = HoverTextButton(title: title, color: index == 0 ? alert.tone.color : .white, target: self, action: #selector(choicePressed(_:)))
            button.tag = index
            return button
        }
    }

    private static func rowWidth(_ buttons: [NSButton]) -> CGFloat {
        buttons.map(\.intrinsicContentSize.width).reduce(0, +) + 8 * CGFloat(max(buttons.count - 1, 0))
    }

    private func titleField(_ alert: NotchAlert) -> NSTextField {
        let title = NSTextField(labelWithString: alert.value.isEmpty ? alert.title : "\(alert.title) · \(alert.value)")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .white
        return title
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

    /// The end of closing where no camera hides the closed shape: it draws in to a small half
    /// circle, which fades, as the panel does. Stops when `while` no longer holds.
    static func vanish(_ fill: CAShapeLayer, in closed: NSRect, ear: CGFloat, while holds: @escaping @MainActor () -> Bool,
                       then done: @escaping @MainActor () -> Void) {
        guard holds() else { return }
        let dot = NotchOutline.dot(midX: closed.midX, top: closed.maxY)
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                guard holds() else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                CATransaction.setCompletionBlock { MainActor.assumeIsolated { if holds() { done() } } }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.2
                fill.opacity = 0
                fill.add(fade, forKey: "vanish")
                CATransaction.commit()
            }
        }
        morph([fill], to: NotchOutline.path(dot, radius: dot.height, ear: ear), spring: false)
        CATransaction.commit()
    }

    static func morph(_ layers: [CAShapeLayer], to target: CGPath, spring: Bool) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for layer in layers {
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
    private func layOut(_ alert: NotchAlert, choices: [NSButton]) -> CGFloat {
        content.subviews.forEach { $0.removeFromSuperview() }
        let closed = closedRect
        let icon = NSImageView()
        icon.image = alert.image ?? NSImage(systemSymbolName: alert.symbol, accessibilityDescription: alert.title)?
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
            let middle = closed.midY, rect = openRect(wing: wing)
            icon.frame = NSRect(x: rect.minX + 14, y: middle - 9, width: 18, height: 18)
            text.frame = NSRect(x: rect.maxX - wing + 8, y: middle - 8, width: textWidth, height: 16)
            content.addSubview(icon)
            content.addSubview(text)
            if let button {
                button.frame = NSRect(x: rect.maxX - 26, y: middle - 9, width: 18, height: 18)
                content.addSubview(button)
            }
            return wing
        case .card:
            let rect = openRect(wing: 0)
            let title = titleField(alert)
            let detail = NSTextField(labelWithString: alert.detail)
            detail.font = .systemFont(ofSize: 12)
            detail.textColor = NSColor.white.withAlphaComponent(0.6)
            for field in [title, detail] { field.lineBreakMode = .byTruncatingTail }
            // Stacked on the camera's centre line: the icon, the title with the value,
            // then the detail.
            let width = rect.width - 32
            for field in [title, detail] { field.alignment = .center }
            let second = extra > (alert.dismissible ? Self.buttonRow : 0) ? Self.titleLine : 0
            if second > 0 {
                title.maximumNumberOfLines = 2
                title.lineBreakMode = .byWordWrapping
                title.cell?.truncatesLastVisibleLine = true
            }
            // One tight block, right under the camera.
            let top = rect.maxY - closedRect.height
            icon.frame = NSRect(x: rect.midX - 10, y: top - 20, width: 20, height: 20)
            title.frame = NSRect(x: rect.midX - width / 2, y: top - 39 - second, width: width, height: 16 + second)
            detail.frame = NSRect(x: rect.midX - width / 2, y: top - 57 - second, width: width, height: 15)
            content.addSubview(icon)
            content.addSubview(title)
            content.addSubview(detail)
            if isQuestion {
                let button = dismissButton(compact: true)
                button.frame = NSRect(x: rect.maxX - 30, y: top - 22, width: 18, height: 18)
                content.addSubview(button)
            }
            if alert.dismissible {
                var buttons = isQuestion ? choices : [dismissButton(compact: false, color: alert.button == nil ? alert.tone.color : .lightGray)]
                if let own = alert.button {
                    let button = HoverTextButton(title: own.title, color: alert.tone.color, target: self, action: #selector(buttonPressed))
                    // Where it leads, as the title is another app's word.
                    if case .page(let url) = own.action { button.toolTip = url.absoluteString }
                    buttons.insert(button, at: 0)
                }
                var x = rect.midX - Self.rowWidth(buttons) / 2
                for button in buttons {
                    let size = button.intrinsicContentSize
                    button.frame = NSRect(x: x, y: top - 69 - second - size.height, width: size.width, height: size.height)
                    content.addSubview(button)
                    x += size.width + 8
                }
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
