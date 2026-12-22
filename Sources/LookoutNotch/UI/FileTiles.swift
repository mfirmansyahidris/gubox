import AppKit
import LookoutKit
import QuickLookThumbnailing

/// A file, app or folder: its icon (or a thumbnail) and name. It can be dragged out to
/// Finder, a message or any app, and clicked.
@MainActor
final class FileTile: NSView, NSDraggingSource {
    let url: URL
    var onClick: ((FileTile) -> Void)?
    /// Called after a drag out ended with a drop somewhere.
    var onDraggedOut: ((FileTile) -> Void)?
    var menuProvider: ((FileTile) -> NSMenu?)?
    /// Pinned: marked with a pin, opens with a click and can't be dragged out.
    var isPinned = false {
        didSet { badge.isHidden = !isPinned }
    }
    private let imageView = NSImageView()
    private let badge = NSImageView()
    private var mouseDownPoint: NSPoint?
    private var tracking: NSTrackingArea?
    static let size = NSSize(width: 92, height: 96)

    init(url: URL, thumbnail: Bool = false) {
        self.url = url
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.cornerRadius = 10
        toolTip = url.path

        imageView.frame = NSRect(x: (Self.size.width - 56) / 2, y: 34, width: 56, height: 56)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = NSWorkspace.shared.icon(forFile: url.path)
        addSubview(imageView)

        let name = IslandUI.label(FileManager.default.displayName(atPath: url.path), size: 10.5, lines: 2)
        name.alignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        name.translatesAutoresizingMaskIntoConstraints = true
        name.frame = NSRect(x: 4, y: 2, width: Self.size.width - 8, height: 30)
        addSubview(name)

        badge.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: L10n.Island.shelfPinned)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        badge.contentTintColor = .systemOrange
        badge.frame = NSRect(x: Self.size.width - 26, y: Self.size.height - 22, width: 14, height: 14)
        badge.isHidden = true
        addSubview(badge)

        if thumbnail { loadThumbnail() }
    }

    required init?(coder: NSCoder) { nil }

    private func loadThumbnail() {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 56, height: 56),
                                                   scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async { self?.imageView.image = image }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = IslandUI.tile.cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?(self) }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isPinned, let start = mouseDownPoint, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
        mouseDownPoint = nil
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(imageView.frame, contents: imageView.image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if mouseDownPoint != nil, bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?(self)
        }
        mouseDownPoint = nil
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : []
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard operation != [] else { return }
        MainActor.assumeIsolated { onDraggedOut?(self) }
    }
}

/// Tiles under an optional heading, in rows that wrap.
struct TileGroup {
    var title: String?
    var symbol: String?
    var tiles: [FileTile]
}

/// Tiles laid out in rows that wrap, inside a vertical scroll view, in groups with
/// optional headings. Accepts files dropped on it when `onDrop` is set.
@MainActor
final class TileGrid: NSView {
    let scroll = NSScrollView()
    private let document = FlippedView()
    private var groups: [TileGroup] = []
    private var headings: [NSView?] = []
    private static let headingHeight: CGFloat = 22
    var onDrop: (([URL]) -> Void)? {
        didSet { registerForDraggedTypes(onDrop == nil ? [] : [.fileURL]) }
    }
    private var isTargeted = false {
        didSet {
            layer?.borderWidth = isTargeted ? 1.5 : 0
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderColor = IslandUI.accent.cgColor
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = document
        IslandUI.pin(scroll, in: self)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ tiles: [FileTile]) {
        show(groups: [TileGroup(tiles: tiles)])
    }

    func show(groups: [TileGroup]) {
        document.subviews.forEach { $0.removeFromSuperview() }
        self.groups = groups.filter { !$0.tiles.isEmpty }
        headings = self.groups.map { group in
            guard let title = group.title else { return nil }
            let label = IslandUI.label(title, size: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            let row = NSStackView(views: [label])
            if let symbol = group.symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let icon = NSImageView(image: image)
                icon.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
                icon.contentTintColor = .secondaryLabelColor
                row.insertView(icon, at: 0, in: .leading)
            }
            row.orientation = .horizontal
            row.spacing = 4
            row.translatesAutoresizingMaskIntoConstraints = true
            return row
        }
        headings.compactMap { $0 }.forEach(document.addSubview)
        self.groups.flatMap(\.tiles).forEach(document.addSubview)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = scroll.contentView.bounds.width
        let size = FileTile.size, gap: CGFloat = 6
        let perRow = max(1, Int((width + gap) / (size.width + gap)))
        var y: CGFloat = 0
        for (group, heading) in zip(groups, headings) {
            if let heading {
                heading.frame = NSRect(x: 4, y: y + 2, width: width - 8, height: Self.headingHeight - 6)
                y += Self.headingHeight
            }
            for (index, tile) in group.tiles.enumerated() {
                let row = index / perRow, column = index % perRow
                tile.frame = NSRect(x: CGFloat(column) * (size.width + gap), y: y + CGFloat(row) * (size.height + gap),
                                    width: size.width, height: size.height)
            }
            let rows = (group.tiles.count + perRow - 1) / perRow
            y += CGFloat(rows) * (size.height + gap) + gap
        }
        document.frame = NSRect(x: 0, y: 0, width: width, height: max(y, scroll.contentView.bounds.height))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isTargeted = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { isTargeted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTargeted = false
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}
