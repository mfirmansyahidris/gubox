import AppKit
import GuBoxKit

/// Colours, text and small views shared by the island's buttons and tabs. The island is
/// always dark, whatever the system appearance.
@MainActor
enum IslandUI {
    static let primary = NSColor(white: 0.93, alpha: 1)
    static let secondary = NSColor(white: 0.58, alpha: 1)
    static let tile = NSColor(white: 1, alpha: 0.07)
    static let tileHover = NSColor(white: 1, alpha: 0.13)
    static let accent = NSColor.systemBlue
    /// The edge of a chosen button, and of what is chosen on the screen: guBOX's purple.
    static let chosen = NSColor(srgbRed: 0.616, green: 0.525, blue: 0.941, alpha: 1)

    /// The height of a tab's title line: the Back button's, so the two line up.
    static let titleHeight: CGFloat = 26

    /// A tab's title over its content, as tall as the Back button beside it.
    static func title(_ text: String) -> NSTextField {
        label(text, size: 13, weight: .semibold)
    }

    static func label(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular,
                      color: NSColor = primary, lines: Int = 1) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.maximumNumberOfLines = lines
        field.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    static func symbol(_ name: String, size: CGFloat = 13, weight: NSFont.Weight = .medium,
                       color: NSColor = primary) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
        view.contentTintColor = color
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    /// A line of warning in an orange box.
    static func warning(_ text: String) -> NSStackView {
        let row = NSStackView(views: [symbol("exclamationmark.triangle.fill", size: 13, color: .systemOrange), label(text, size: 12)])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 9, left: 14, bottom: 9, right: 14)
        row.wantsLayer = true
        row.layer?.cornerRadius = 10
        row.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.16).cgColor
        return row
    }

    /// A plain text button in the island's style.
    static func textButton(_ title: String, target: AnyObject?, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .inline
        button.controlSize = .small
        button.contentTintColor = primary
        button.appearance = NSAppearance(named: .darkAqua)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    /// A centred message, with an optional button under it, for empty tabs and
    /// tabs waiting for a permission.
    static func placeholder(symbol name: String, text: String, button: NSButton? = nil) -> NSView {
        let icon = symbol(name, size: 22, weight: .light, color: secondary)
        let message = label(text, size: 12, color: secondary, lines: 3)
        message.alignment = .center
        message.preferredMaxLayoutWidth = 360
        var views: [NSView] = [icon, message]
        if let button { views.append(button) }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor, constant: -24)
        ])
        return container
    }

    /// Fills `container` with `child`, edge to edge.
    /// Marks the view that spans the whole open island, for content that reaches its edges.
    static let islandBodyID = NSUserInterfaceItemIdentifier("island.body")

    static func pin(_ child: NSView, in container: NSView, inset: CGFloat = 0) {
        child.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
            child.topAnchor.constraint(equalTo: container.topAnchor, constant: inset),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -inset)
        ])
    }

    /// A vertical scrolling list whose rows are added to the returned stack.
    static func scrollingList(spacing: CGFloat = 4) -> (scroll: NSScrollView, stack: NSStackView) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = document
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        return (scroll, stack)
    }

    static func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Top-left origin, for scrolling lists that start at the top.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A rounded row that highlights under the pointer and calls `onClick`.
@MainActor
class IslandRow: NSView {
    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    private var tracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = IslandUI.tile.cgColor
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = IslandUI.tileHover.cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = IslandUI.tile.cgColor }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    /// A short flash after an action such as copying.
    func flash() {
        layer?.backgroundColor = IslandUI.accent.withAlphaComponent(0.45).cgColor
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.layer?.backgroundColor = IslandUI.tile.cgColor
        }
    }
}

/// A question mark that shows a short text beside it while the pointer is on it. Not on a
/// click: a popover that takes the focus would close the island.
@MainActor
final class HelpMark: NSView {
    private let text: String
    private var popover: NSPopover?

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
        let icon = IslandUI.symbol("questionmark.circle", size: 13, weight: .regular, color: IslandUI.secondary)
        addSubview(icon)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: 18),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(text)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { show() }
    override func mouseExited(with event: NSEvent) { hide() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { hide() }
    }

    func show() {
        guard popover == nil, window != nil else { return }
        let label = IslandUI.label(text, size: 12, lines: 0)
        label.preferredMaxLayoutWidth = 220
        let content = NSViewController()
        content.view = NSView()
        IslandUI.pin(label, in: content.view, inset: 12)
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = content
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxX)
        self.popover = popover
    }

    private func hide() {
        popover?.close()
        popover = nil
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}

extension Date {
    /// "09:30" in the user's locale.
    var shortTime: String { formatted(date: .omitted, time: .shortened) }
}

/// "4:59" or "1:02:03".
/// Elapsed time to the millisecond: "1:05.123", or "1:02:05.123" past an hour.
func formatPrecise(_ seconds: TimeInterval) -> String {
    let millis = max(0, Int((seconds * 1000).rounded(.down)))
    let total = millis / 1000, ms = millis % 1000
    let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
    return hours > 0 ? String(format: "%d:%02d:%02d.%03d", hours, minutes, secs, ms)
        : String(format: "%d:%02d.%03d", minutes, secs, ms)
}

/// A choice of minutes: "45 min", "2 h", "1 h 30".
func formatMinutes(_ minutes: Int) -> String {
    guard minutes >= 60 else { return L10n.Island.minutes(minutes) }
    let hours = minutes / 60, rest = minutes % 60
    return rest == 0 ? "\(hours) h" : "\(hours) h \(rest)"
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
}
