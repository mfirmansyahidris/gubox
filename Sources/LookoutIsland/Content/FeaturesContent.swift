import AppKit
import LookoutKit

/// The Features tab: round buttons spread evenly across the island. A button with
/// controls (keep awake, timer, stopwatch) opens them in a circle that grows out of it;
/// Back shrinks it into the button again.
@MainActor
final class FeaturesContent: NSObject, IslandContent {
    private let grid = FeaturesView()
    var view: NSView { grid }
    private let actions: IslandActions
    private var buttons: [FeatureButton] = []
    private let panel = NSView()
    private let panelMask = CAShapeLayer()
    private var panelStack: NSStackView?
    private var openKind: IslandButtonKind?
    private var openCenter = CGPoint.zero
    /// Choices in the open panel, kept while it is open.
    private var awakeChoice: Int? = 60
    private var timerChoice = 10
    private var bigTime: NSTextField?

    init(actions: IslandActions, kinds: [IslandButtonKind], background: NSColor) {
        self.actions = actions
        super.init()
        buttons = kinds.map { kind in
            let button = FeatureButton(kind: kind)
            button.onPress = { [weak self] in self?.press($0) }
            view.addSubview(button)
            return button
        }
        grid.buttons = buttons

        panel.wantsLayer = true
        panel.layer?.backgroundColor = background.cgColor
        panel.layer?.mask = panelMask
        panel.isHidden = true
        panel.autoresizingMask = [.width, .height]
        view.addSubview(panel)
        refresh()
    }

    func didHide() { closePanel(animated: false) }

    // MARK: Buttons

    func refresh() {
        for button in buttons {
            button.status = status(for: button.kind)
        }
        refreshPanel()
    }

    private func status(for kind: IslandButtonKind) -> String {
        switch kind {
        case .keepAwake:
            guard actions.keepsAwake else { return "" }
            return actions.keepAwakeUntil.map { formatDuration($0.timeIntervalSinceNow) } ?? L10n.Island.on
        case .timer:
            if actions.timerFinishedAt != nil { return "0:00" }
            return actions.timerIsSet ? formatDuration(actions.timerLeft) : ""
        case .stopwatch:
            return actions.stopwatchIsSet ? formatDuration(actions.stopwatchElapsed) : ""
        case .clock:
            return ""
        }
    }

    private func press(_ button: FeatureButton) {
        if button.kind == .clock {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.clock") {
                NSWorkspace.shared.open(app)
            }
            return
        }
        openPanel(for: button)
    }

    // MARK: The panel that grows out of a button

    private func openPanel(for button: FeatureButton) {
        openKind = button.kind
        openCenter = view.convert(button.circleCenter, from: button)
        panel.frame = view.bounds
        panelMask.frame = panel.bounds
        buildPanel()
        panel.isHidden = false
        animateMask(from: FeatureButton.diameter / 2, to: coveringRadius, completion: nil)
    }

    private func closePanel(animated: Bool) {
        guard openKind != nil else { return }
        openKind = nil
        guard animated else {
            panel.isHidden = true
            return
        }
        animateMask(from: coveringRadius, to: FeatureButton.diameter / 2) { [weak self] in
            guard self?.openKind == nil else { return }
            self?.panel.isHidden = true
        }
    }

    private var coveringRadius: CGFloat {
        let corners = [CGPoint.zero, CGPoint(x: view.bounds.width, y: 0),
                       CGPoint(x: 0, y: view.bounds.height), CGPoint(x: view.bounds.width, y: view.bounds.height)]
        return corners.map { hypot($0.x - openCenter.x, $0.y - openCenter.y) }.max() ?? 400
    }

    private func circle(_ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: openCenter.x - radius, y: openCenter.y - radius, width: radius * 2, height: radius * 2),
               transform: nil)
    }

    private func animateMask(from: CGFloat, to: CGFloat, completion: (@MainActor () -> Void)?) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = panelMask.presentation()?.path ?? circle(from)
        animation.toValue = circle(to)
        animation.duration = reduceMotion ? 0.01 : 0.45
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        panelMask.path = circle(to)
        panelMask.add(animation, forKey: "grow")
        CATransaction.commit()
    }

    private func buildPanel() {
        panel.subviews.forEach { $0.removeFromSuperview() }
        bigTime = nil
        let back = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L10n.Island.back)!,
                            target: self, action: #selector(backPressed))
        back.isBordered = false
        back.contentTintColor = IslandUI.secondary
        back.frame = NSRect(x: 0, y: panel.bounds.height - 26, width: 26, height: 26)
        back.autoresizingMask = [.minYMargin]
        back.toolTip = L10n.Island.back
        panel.addSubview(back)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
        ])
        panelStack = stack
        fillPanel()
    }

    /// Rebuilds the panel's controls for the current state.
    private func fillPanel() {
        guard let stack = panelStack, let kind = openKind else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch kind {
        case .keepAwake:
            stack.addArrangedSubview(IslandUI.label(L10n.Island.buttonKeepAwake, size: 15, weight: .medium))
            if actions.keepsAwake {
                bigTime = time(status(for: .keepAwake))
                stack.addArrangedSubview(bigTime!)
                stack.addArrangedSubview(action(L10n.Island.turnOff) { [weak self] in
                    self?.actions.stopKeepingAwake()
                    self?.fillPanel()
                })
            } else {
                let choices: [(String, Int?)] = [15, 30, 60, 120].map { (L10n.Island.minutes($0), $0) } + [(L10n.Island.untilOff, nil)]
                stack.addArrangedSubview(options(choices.map(\.0), selected: choices.firstIndex { $0.1 == awakeChoice } ?? 0) { [weak self] index in
                    self?.awakeChoice = choices[index].1
                })
                stack.addArrangedSubview(action(L10n.Island.turnOn) { [weak self] in
                    guard let self else { return }
                    self.actions.keepAwake(minutes: self.awakeChoice)
                    self.closePanel(animated: true)
                })
            }
        case .timer:
            if actions.timerIsSet || actions.timerFinishedAt != nil {
                bigTime = time(actions.timerFinishedAt != nil ? "0:00" : formatDuration(actions.timerLeft))
                stack.addArrangedSubview(bigTime!)
                var row: [NSView] = []
                if actions.timerEnd != nil {
                    row.append(action(L10n.Island.timerPause) { [weak self] in self?.actions.pauseTimer(); self?.fillPanel() })
                } else if actions.timerPausedLeft != nil {
                    row.append(action(L10n.Island.timerResume) { [weak self] in self?.actions.resumeTimer(); self?.fillPanel() })
                }
                row.append(action(L10n.Island.timerCancel, color: IslandUI.secondary) { [weak self] in
                    self?.actions.cancelTimer()
                    self?.fillPanel()
                })
                stack.addArrangedSubview(hstack(row))
            } else {
                let minutes = [1, 5, 10, 15, 25, 30, 45, 60]
                bigTime = time(formatDuration(TimeInterval(timerChoice * 60)))
                stack.addArrangedSubview(bigTime!)
                stack.addArrangedSubview(options(minutes.map(String.init), selected: minutes.firstIndex(of: timerChoice) ?? 2) { [weak self] index in
                    guard let self else { return }
                    self.timerChoice = minutes[index]
                    self.bigTime?.stringValue = formatDuration(TimeInterval(self.timerChoice * 60))
                })
                stack.addArrangedSubview(action(L10n.Island.start) { [weak self] in
                    guard let self else { return }
                    self.actions.startTimer(minutes: self.timerChoice)
                    self.closePanel(animated: true)
                })
            }
        case .stopwatch:
            bigTime = time(formatDuration(actions.stopwatchElapsed))
            stack.addArrangedSubview(bigTime!)
            let toggle = actions.stopwatchRuns
                ? action(L10n.Island.timerPause) { [weak self] in self?.actions.pauseStopwatch(); self?.fillPanel() }
                : action(actions.stopwatchIsSet ? L10n.Island.timerResume : L10n.Island.start) { [weak self] in
                    self?.actions.startStopwatch()
                    self?.fillPanel()
                }
            stack.addArrangedSubview(hstack([toggle, action(L10n.Island.stopwatchReset, color: IslandUI.secondary) { [weak self] in
                self?.actions.resetStopwatch()
                self?.fillPanel()
            }]))
        case .clock:
            break
        }
    }

    /// Keeps the big time current while the panel is open.
    private func refreshPanel() {
        guard let kind = openKind, let bigTime else { return }
        switch kind {
        case .keepAwake where actions.keepsAwake: bigTime.stringValue = status(for: .keepAwake)
        case .timer where actions.timerIsSet: bigTime.stringValue = formatDuration(actions.timerLeft)
        case .stopwatch: bigTime.stringValue = formatDuration(actions.stopwatchElapsed)
        default: break
        }
    }

    @objc private func backPressed() { closePanel(animated: true) }

    // MARK: Plain controls

    private func time(_ text: String) -> NSTextField {
        let label = IslandUI.label(text)
        label.font = .monospacedDigitSystemFont(ofSize: 40, weight: .regular)
        return label
    }

    private func hstack(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 16
        return row
    }

    /// Text choices: the selected one bright, the others dim.
    private func options(_ titles: [String], selected: Int, onPick: @escaping (Int) -> Void) -> NSStackView {
        var buttons: [NSButton] = []
        func paint(_ chosen: Int) {
            for (index, button) in buttons.enumerated() {
                button.attributedTitle = NSAttributedString(string: titles[index], attributes: [
                    .foregroundColor: index == chosen ? IslandUI.primary : IslandUI.secondary,
                    .font: NSFont.systemFont(ofSize: 14, weight: index == chosen ? .medium : .regular)
                ])
            }
        }
        for index in titles.indices {
            let button = ClosureButton { onPick(index); paint(index) }
            button.isBordered = false
            buttons.append(button)
        }
        paint(selected)
        let row = hstack(buttons)
        row.spacing = 10
        return row
    }

    private func action(_ title: String, color: NSColor = .systemBlue, handler: @escaping () -> Void) -> NSButton {
        let button = ClosureButton(handler: handler)
        button.isBordered = false
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: color, .font: NSFont.systemFont(ofSize: 15, weight: .medium)
        ])
        return button
    }
}

/// Lays the buttons out in one row, spread evenly: equal room left, right and between.
final class FeaturesView: NSView {
    var buttons: [FeatureButton] = []

    override func layout() {
        super.layout()
        let size = FeatureButton.size
        let count = CGFloat(buttons.count)
        let gap = max(0, (bounds.width - count * size.width) / (count + 1))
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: gap + CGFloat(index) * (size.width + gap),
                                  y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        }
    }
}

/// A round button with its name under it, and a short status (time left) under that.
@MainActor
final class FeatureButton: NSView {
    let kind: IslandButtonKind
    var onPress: ((FeatureButton) -> Void)?
    private let circle = NSView()
    private let statusLabel = IslandUI.label("", size: 11)
    static let diameter: CGFloat = 58
    static let size = NSSize(width: 96, height: 112)

    var status: String {
        get { statusLabel.stringValue }
        set { statusLabel.stringValue = newValue }
    }

    /// The circle's centre in this view's coordinates.
    var circleCenter: CGPoint { CGPoint(x: circle.frame.midX, y: circle.frame.midY) }

    init(kind: IslandButtonKind) {
        self.kind = kind
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        toolTip = kind.caption
        circle.wantsLayer = true
        circle.layer?.cornerRadius = Self.diameter / 2
        circle.layer?.backgroundColor = NSColor(white: 1, alpha: 0.09).cgColor
        circle.frame = NSRect(x: (Self.size.width - Self.diameter) / 2, y: Self.size.height - Self.diameter,
                              width: Self.diameter, height: Self.diameter)
        addSubview(circle)

        let icon = NSImageView(frame: circle.bounds)
        icon.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)?
            .withSymbolConfiguration(.init(pointSize: 22, weight: .regular))
        icon.contentTintColor = IslandUI.primary
        icon.imageScaling = .scaleNone
        circle.addSubview(icon)

        let name = IslandUI.label(kind.title, size: 12, color: IslandUI.secondary)
        name.translatesAutoresizingMaskIntoConstraints = true
        name.alignment = .center
        name.frame = NSRect(x: 0, y: 30, width: Self.size.width, height: 16)
        addSubview(name)

        statusLabel.translatesAutoresizingMaskIntoConstraints = true
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .systemOrange
        statusLabel.alignment = .center
        statusLabel.frame = NSRect(x: 0, y: 10, width: Self.size.width, height: 15)
        addSubview(statusLabel)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) { circle.layer?.opacity = 0.7 }

    override func mouseUp(with event: NSEvent) {
        circle.layer?.opacity = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?(self) }
    }
}

/// A button that runs a closure.
final class ClosureButton: NSButton {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        target = self
        action = #selector(run)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func run() { handler() }
}
