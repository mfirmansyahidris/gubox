import AppKit
import LookoutKit

/// Hides the menu bar icons the user put left of Lookout's divider.
///
/// Two items of Lookout's own: an arrow, and a divider to its left. Collapsing makes the
/// divider very wide, which pushes every icon left of it off screen; macOS keeps the
/// order. No other app's icon is touched, so no permission is needed. The icons appear
/// and disappear at once (macOS does not slide them), so only the arrow animates.
@MainActor
final class MenuBarCollapser: NSObject {
    private let settings: AppSettings
    /// Lookout's metric items, which must stay right of the arrow.
    private let ownItems: () -> [(name: String, frame: NSRect)]
    private var placing: Task<Void, Never>?
    private var arrow: NSStatusItem?
    private var divider: NSStatusItem?
    private(set) var isCollapsed = false
    private var autoCollapse: Task<Void, Never>?
    private var spin: Timer?
    /// The arrow's angle in degrees: 0 points left (icons are hidden), 180 right.
    private var angle: CGFloat = 0

    private static let dividerLength: CGFloat = 12
    private static let collapsedLength: CGFloat = 10_000
    private static let spinDuration: CFTimeInterval = 0.22

    init(settings: AppSettings, ownItems: @escaping () -> [(name: String, frame: NSRect)]) {
        self.settings = settings
        self.ownItems = ownItems
    }

    func install() {
        ObservationLoop.run { [weak self] in
            guard let self else { return }
            self.setEnabled(self.settings.menuBarCollapseEnabled)
            _ = self.settings.menuBarAutoCollapse
        }
    }

    // MARK: - Items

    private func setEnabled(_ enabled: Bool) {
        if enabled, arrow == nil, placing == nil {
            // macOS puts later items further left, so create the arrow and the divider
            // after Lookout's own items exist: divider, arrow, then Lookout's items.
            placing = Task { [weak self] in
                for _ in 0..<30 {
                    guard let self, !Task.isCancelled else { return }
                    let frames = self.ownItems().map(\.frame)
                    if !frames.isEmpty && frames.allSatisfy(Self.isPlaced) { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                guard let self, !Task.isCancelled else { return }
                self.placing = nil
                guard self.settings.menuBarCollapseEnabled else { return }
                self.createItems()
            }
        } else if !enabled {
            placing?.cancel()
            placing = nil
            removeItems()
        }
    }

    private func removeItems() {
        guard let arrow, let divider else { return }
        autoCollapse?.cancel()
        spin?.invalidate()
        NSStatusBar.system.removeStatusItem(arrow)
        NSStatusBar.system.removeStatusItem(divider)
        self.arrow = nil
        self.divider = nil
        isCollapsed = false
    }

    /// Lookout's items were created anew and now sit left of the divider. Unless the
    /// user placed the divider themselves (macOS then saves its position), create the
    /// arrow and the divider again so they land left of those items.
    func ownItemsRecreated() {
        guard settings.menuBarCollapseEnabled, arrow != nil else { return }
        let saved = UserDefaults.standard.object(forKey: "NSStatusItem Preferred Position lookout.collapse.divider") != nil
        guard !saved else { return }
        removeItems()
        setEnabled(true)
    }

    private func createItems() {
        let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        arrow.autosaveName = "lookout.collapse.arrow"
        arrow.button?.target = self
        arrow.button?.action = #selector(arrowClicked)
        self.arrow = arrow

        let divider = NSStatusBar.system.statusItem(withLength: Self.dividerLength)
        divider.autosaveName = "lookout.collapse.divider"
        divider.button?.setAccessibilityLabel(L10n.MenuBar.divider)
        self.divider = divider

        expand(animated: false)
        // Start hidden once macOS has placed the items.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.collapse(animated: false)
        }
    }

    @objc private func arrowClicked() {
        isCollapsed ? expand(animated: true) : collapse(animated: true)
    }

    private func collapse(animated: Bool) {
        guard let arrow, let divider, !isCollapsed else { return }
        // A divider right of the arrow would push the arrow itself off screen, with no way
        // back. Collapse only when both are on screen and the divider is on the left.
        guard let dividerFrame = divider.button?.window?.frame, let arrowFrame = arrow.button?.window?.frame,
              Self.isOnScreen(dividerFrame), Self.isOnScreen(arrowFrame),
              dividerFrame.maxX <= arrowFrame.minX + 1 else {
            arrow.button?.toolTip = L10n.MenuBar.howToSteps
            return
        }
        autoCollapse?.cancel()
        isCollapsed = true
        divider.button?.image = nil
        divider.length = Self.collapsedLength
        arrow.button?.setAccessibilityLabel(L10n.MenuBar.show)
        arrow.button?.toolTip = L10n.MenuBar.show
        turnArrow(to: 0, animated: animated)
        verifyArrowVisible()
    }

    /// Should the arrow have gone off screen after all, show everything again.
    private func verifyArrowVisible() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, self.isCollapsed, let arrow = self.arrow else { return }
            let frame = arrow.button?.window?.frame ?? .zero
            if !Self.isOnScreen(frame) {
                self.expand(animated: false)
            }
        }
    }

    /// On screen and laid out: a new item's window sits at x = 0 until macOS places it.
    private static func isPlaced(_ frame: NSRect) -> Bool {
        frame.minX > 0 && isOnScreen(frame)
    }

    private static func isOnScreen(_ frame: NSRect) -> Bool {
        frame.width > 0 && NSScreen.screens.contains { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
    }

    private func expand(animated: Bool) {
        guard let arrow, let divider else { return }
        isCollapsed = false
        divider.length = Self.dividerLength
        divider.button?.image = Self.dividerImage
        arrow.button?.setAccessibilityLabel(L10n.MenuBar.hide)
        arrow.button?.toolTip = L10n.MenuBar.hide
        turnArrow(to: 180, animated: animated)
        scheduleAutoCollapse()
    }

    private func scheduleAutoCollapse() {
        autoCollapse?.cancel()
        guard let delay = settings.menuBarAutoCollapse.duration else { return }
        autoCollapse = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            // Wait while the pointer is in the menu bar: the user may be about to click an icon.
            if Self.pointerIsInMenuBar {
                self.scheduleAutoCollapse()
            } else {
                self.collapse(animated: true)
            }
        }
    }

    private static var pointerIsInMenuBar: Bool {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return false }
        return point.y >= screen.visibleFrame.maxY
    }

    // MARK: - Arrow

    /// Turns the arrow half a circle; the only motion, since the icons themselves jump.
    private func turnArrow(to target: CGFloat, animated: Bool) {
        spin?.invalidate()
        guard animated, angle != target else {
            angle = target
            arrow?.button?.image = Self.arrowImage(angle: target)
            return
        }
        let start = angle
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            let finished = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return true }
                let t = min(1, (CACurrentMediaTime() - began) / Self.spinDuration)
                let eased = 1 - pow(1 - t, 3)
                self.angle = start + (target - start) * eased
                self.arrow?.button?.image = Self.arrowImage(angle: self.angle)
                return t >= 1
            }
            if finished { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        spin = timer
    }

    private static let chevron: NSImage = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        return NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) ?? NSImage()
    }()

    private static func arrowImage(angle: CGFloat) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: -angle * .pi / 180)
            let symbol = chevron.size
            chevron.draw(in: NSRect(x: -symbol.width / 2, y: -symbol.height / 2, width: symbol.width, height: symbol.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private static let dividerImage: NSImage = {
        let image = NSImage(size: NSSize(width: 2, height: 16), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0), xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
