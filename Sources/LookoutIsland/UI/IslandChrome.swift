import AppKit
import LookoutKit

/// One round button of the row at the top of the island, with a caption under it
/// ("On", "4:59", …).
@MainActor
final class RoundButton: NSView {
    let kind: IslandButtonKind
    var onPress: ((RoundButton) -> Void)?
    private let circle = NSView()
    private let icon: NSImageView
    private let caption: NSTextField
    static let diameter: CGFloat = 34
    static let height: CGFloat = 52

    init(kind: IslandButtonKind) {
        self.kind = kind
        icon = IslandUI.symbol(kind.symbol, size: 14)
        caption = IslandUI.label(kind.title, size: 10, color: IslandUI.secondary)
        caption.alignment = .center
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = kind.title
        circle.wantsLayer = true
        circle.layer?.cornerRadius = Self.diameter / 2
        circle.layer?.backgroundColor = IslandUI.tile.cgColor
        circle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(circle)
        circle.addSubview(icon)
        addSubview(caption)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 64),
            heightAnchor.constraint(equalToConstant: Self.height),
            circle.topAnchor.constraint(equalTo: topAnchor),
            circle.centerXAnchor.constraint(equalTo: centerXAnchor),
            circle.widthAnchor.constraint(equalToConstant: Self.diameter),
            circle.heightAnchor.constraint(equalToConstant: Self.diameter),
            icon.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: circle.centerYAnchor),
            caption.topAnchor.constraint(equalTo: circle.bottomAnchor, constant: 4),
            caption.leadingAnchor.constraint(equalTo: leadingAnchor),
            caption.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func update(caption text: String, isActive: Bool) {
        caption.stringValue = text
        caption.textColor = isActive ? IslandUI.primary : IslandUI.secondary
        circle.layer?.backgroundColor = (isActive ? IslandUI.accent : IslandUI.tile).cgColor
    }

    override func mouseDown(with event: NSEvent) {
        circle.layer?.opacity = 0.7
    }

    override func mouseUp(with event: NSEvent) {
        circle.layer?.opacity = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?(self) }
    }

    /// Where a menu for this button opens: under the circle.
    var menuPoint: NSPoint { NSPoint(x: bounds.midX - 20, y: bounds.minY - 4) }
    override var isFlipped: Bool { true }
}

/// The row of tabs under the buttons: symbol and name, the selected one highlighted.
@MainActor
final class IslandTabBar: NSView {
    var onSelect: ((IslandTabKind) -> Void)?
    private var items: [IslandTabKind: NSButton] = [:]
    private let stack = NSStackView()
    static let height: CGFloat = 26

    init(tabs: [IslandTabKind]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor)
        ])
        for kind in tabs {
            let button = NSButton(title: " " + kind.title, image: NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)!,
                                  target: self, action: #selector(pick(_:)))
            button.imagePosition = .imageLeading
            button.isBordered = false
            button.font = .systemFont(ofSize: 11.5, weight: .medium)
            button.wantsLayer = true
            button.layer?.cornerRadius = 7
            button.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalToConstant: Self.height).isActive = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: button.intrinsicContentSize.width + 18).isActive = true
            stack.addArrangedSubview(button)
            items[kind] = button
        }
    }

    required init?(coder: NSCoder) { nil }

    func select(_ kind: IslandTabKind) {
        for (tab, button) in items {
            let selected = tab == kind
            button.contentTintColor = selected ? IslandUI.primary : IslandUI.secondary
            button.attributedTitle = NSAttributedString(string: " " + tab.title, attributes: [
                .foregroundColor: selected ? IslandUI.primary : IslandUI.secondary,
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium)
            ])
            button.layer?.backgroundColor = selected ? IslandUI.tileHover.cgColor : NSColor.clear.cgColor
        }
    }

    @objc private func pick(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let kind = IslandTabKind(rawValue: raw) else { return }
        onSelect?(kind)
    }
}
