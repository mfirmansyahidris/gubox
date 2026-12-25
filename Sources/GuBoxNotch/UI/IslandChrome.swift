import AppKit
import GuBoxKit

/// The tabs as icons beside the camera, in the notch's row: the left tabs to the left
/// of the camera, the right tabs to the right. The selected one is highlighted; a tab
/// with something new carries a small dot.
@MainActor
final class TabIconBand: NSView {
    var onSelect: ((IslandTabKind) -> Void)?
    private var icons: [IslandTabKind: NSButton] = [:]
    private var dots: [IslandTabKind: NSView] = [:]
    /// Left to right, for ⌘1 to ⌘9.
    private(set) var order: [IslandTabKind] = []
    private static let size: CGFloat = 24
    /// Room kept clear at the island's edges, clear of the rounded corners.
    private static let edge: CGFloat = 18
    private static let gap: CGFloat = 10
    private static let idle = NSColor(white: 1, alpha: 0.32)
    private static let active = NSColor(white: 1, alpha: 0.78)

    /// `camera`: where it is in the band, when the notch is not at the camera.
    init(frame: NSRect, left: [IslandTabKind], right: [IslandTabKind], camera: NSRect? = nil) {
        super.init(frame: frame)
        order = left + right
        // The left icons sit packed against the island's left edge, the right icons
        // against its right edge.
        let hidden = camera.map { $0.minX - Self.gap - Self.size...$0.maxX + Self.gap }
        var x = Self.edge
        for kind in left {
            if let hidden, hidden.contains(x) { x = hidden.upperBound }
            add(kind, x: x)
            x += Self.size + Self.gap
        }
        x = frame.width - Self.edge - Self.size
        for kind in right.reversed() {
            if let hidden, hidden.contains(x) { x = hidden.lowerBound }
            add(kind, x: x)
            x -= Self.size + Self.gap
        }
    }

    required init?(coder: NSCoder) { nil }

    private func add(_ kind: IslandTabKind, x: CGFloat) {
        let size = Self.size
        let button = NSButton(frame: NSRect(x: x, y: (bounds.height - size) / 2, width: size, height: size))
        button.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.toolTip = kind.title
        button.target = self
        button.action = #selector(pick(_:))
        button.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
        button.contentTintColor = Self.idle
        addSubview(button)
        icons[kind] = button

        let dot = NSView(frame: NSRect(x: button.frame.maxX - 6, y: button.frame.maxY - 7, width: 5, height: 5))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2.5
        dot.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.8).cgColor
        dot.isHidden = true
        addSubview(dot)
        dots[kind] = dot
    }

    func select(_ kind: IslandTabKind) {
        for (tab, button) in icons {
            let selected = tab == kind
            button.contentTintColor = selected ? Self.active : Self.idle
            button.layer?.backgroundColor = selected ? NSColor(white: 1, alpha: 0.08).cgColor : nil
        }
    }

    /// Puts the dot on `kind` only; nil clears it.
    func mark(_ kind: IslandTabKind?) {
        for (tab, dot) in dots { dot.isHidden = tab != kind }
    }

    @objc private func pick(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let kind = IslandTabKind(rawValue: raw) else { return }
        onSelect?(kind)
    }
}
