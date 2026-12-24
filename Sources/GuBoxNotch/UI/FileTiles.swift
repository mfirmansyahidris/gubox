import AppKit
import GuBoxKit
import QuickLookThumbnailing

/// A file, app or folder: its icon (or a thumbnail) and name. It can be dragged out to
/// Finder, a message or any app, and clicked. Selected with others, they go together.
@MainActor
final class FileTile: NSView, NSDraggingSource {
    let url: URL
    var onClick: ((FileTile) -> Void)?
    /// Called with every tile dragged, after a drag out ended with a drop somewhere.
    var onDraggedOut: (([FileTile]) -> Void)?
    var menuProvider: ((FileTile) -> NSMenu?)?
    /// Pinned: marked with a pin, opens with a click and can't be dragged out.
    var isPinned = false {
        didSet { badge.isHidden = !isPinned }
    }
    fileprivate(set) var isSelected = false {
        didSet { if isSelected != oldValue { updateBackground() } }
    }
    fileprivate weak var grid: TileGrid?
    /// What a drag or a menu on this tile is about: the whole selection when it is part of it.
    var picked: [FileTile] { isSelected ? grid?.selected ?? [self] : [self] }
    private let imageView = NSImageView()
    private let name: NSTextField
    private let badge = NSImageView()
    private var press: NSEvent?
    private var isBanding = false
    private var dragged: [FileTile] = []
    private var isHovered = false {
        didSet { updateBackground() }
    }
    private var tracking: NSTrackingArea?
    static let size = NSSize(width: 92, height: 96)

    init(url: URL, thumbnail: Bool = false) {
        self.url = url
        name = IslandUI.label(FileManager.default.displayName(atPath: url.path), size: 10.5, lines: 2)
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.cornerRadius = 10
        toolTip = url.path

        imageView.frame = NSRect(x: (Self.size.width - 56) / 2, y: 34, width: 56, height: 56)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = NSWorkspace.shared.icon(forFile: url.path)
        addSubview(imageView)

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

    /// Where its picture is on the screen.
    var pictureOnScreen: NSRect? { window?.convertToScreen(convert(imageView.frame, to: nil)) }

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

    private func updateBackground() {
        layer?.backgroundColor = isSelected ? IslandUI.accent.withAlphaComponent(0.4).cgColor
            : isHovered ? IslandUI.tile.cgColor : nil
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func menu(for event: NSEvent) -> NSMenu? {
        if !isSelected { grid?.select([]) }
        return menuProvider?(self)
    }

    override func mouseDown(with event: NSEvent) {
        press = event
    }

    override func mouseDragged(with event: NSEvent) {
        if isBanding {
            grid?.drawBand(to: event)
            return
        }
        guard let start = press, hypot(event.locationInWindow.x - start.locationInWindow.x,
                                       event.locationInWindow.y - start.locationInWindow.y) > 4 else { return }
        press = nil
        // Beside the icon and the name, a drag draws a box around tiles, as in Finder.
        let point = convert(start.locationInWindow, from: nil)
        guard imageView.frame.contains(point) || name.frame.contains(point) else {
            isBanding = true
            grid?.startBand(at: start)
            grid?.drawBand(to: event)
            return
        }
        guard !isPinned else { return }
        dragged = picked.filter { !$0.isPinned }
        let items = dragged.map { tile in
            let item = NSDraggingItem(pasteboardWriter: tile.url as NSURL)
            item.setDraggingFrame(convert(tile.imageView.frame, from: tile), contents: tile.imageView.image)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    /// A click opens; with ⌘ or ⇧ it selects.
    override func mouseUp(with event: NSEvent) {
        if isBanding {
            isBanding = false
            grid?.endBand()
        } else if let press, bounds.contains(convert(event.locationInWindow, from: nil)) {
            if press.modifierFlags.contains(.command) {
                grid?.toggle(self)
            } else if press.modifierFlags.contains(.shift) {
                grid?.extendSelection(to: self)
            } else {
                grid?.select([])
                onClick?(self)
            }
        }
        press = nil
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : []
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        MainActor.assumeIsolated {
            let tiles = dragged
            dragged = []
            if operation != [] { onDraggedOut?(tiles) }
        }
    }
}

/// Tiles under an optional heading, in rows that wrap.
struct TileGroup {
    var title: String?
    var symbol: String?
    var tiles: [FileTile]
}

/// Tiles laid out in rows that wrap, inside a vertical scroll view, in groups with
/// optional headings. Several are selected with a box drawn around them, ⌘-click or
/// ⇧-click. Accepts files dropped on it when `onDrop` is set.
@MainActor
final class TileGrid: NSView {
    let scroll = NSScrollView()
    private let document = FlippedView()
    private var groups: [TileGroup] = []
    private var headings: [NSView?] = []
    private var tiles: [FileTile] { groups.flatMap(\.tiles) }
    var selected: [FileTile] { tiles.filter(\.isSelected) }
    /// Where a ⇧-click's range starts: the last tile ⌘- or ⇧-clicked.
    private weak var anchor: FileTile?
    /// The box being drawn: where it started, and what was selected before it.
    private let band = NSView()
    private var bandStart: NSPoint?
    private var bandBase: [FileTile] = []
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
        band.wantsLayer = true
        band.layer?.backgroundColor = IslandUI.accent.withAlphaComponent(0.15).cgColor
        band.layer?.borderColor = IslandUI.accent.cgColor
        band.layer?.borderWidth = 1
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
        for tile in self.groups.flatMap(\.tiles) {
            tile.grid = self
            document.addSubview(tile)
        }
        needsLayout = true
    }

    /// The tile of `url`, scrolled into view.
    func reveal(_ url: URL) -> FileTile? {
        layoutSubtreeIfNeeded()
        guard let tile = tiles.first(where: { $0.url == url }) else { return nil }
        tile.scrollToVisible(tile.bounds)
        return tile
    }

    // MARK: Selecting

    func select(_ chosen: [FileTile]) {
        for tile in tiles { tile.isSelected = chosen.contains { $0 === tile } }
    }

    fileprivate func toggle(_ tile: FileTile) {
        tile.isSelected.toggle()
        anchor = tile
    }

    /// Every tile from the last one picked to this one, on top of what is selected.
    fileprivate func extendSelection(to tile: FileTile) {
        let tiles = self.tiles
        guard let end = tiles.firstIndex(where: { $0 === tile }) else { return }
        let start = tiles.firstIndex { $0 === anchor } ?? tiles.firstIndex(where: \.isSelected) ?? end
        for index in min(start, end)...max(start, end) { tiles[index].isSelected = true }
        anchor = tile
    }

    // Presses on the empty space around the tiles arrive here.
    override func mouseDown(with event: NSEvent) { startBand(at: event) }
    override func mouseDragged(with event: NSEvent) { drawBand(to: event) }
    override func mouseUp(with event: NSEvent) { endBand() }

    /// With ⌘ or ⇧ the box adds to the selection; without, it starts a new one.
    fileprivate func startBand(at event: NSEvent) {
        bandStart = document.convert(event.locationInWindow, from: nil)
        bandBase = event.modifierFlags.isDisjoint(with: [.command, .shift]) ? [] : selected
        select(bandBase)
    }

    fileprivate func drawBand(to event: NSEvent) {
        guard let start = bandStart else { return }
        document.autoscroll(with: event)
        let end = document.convert(event.locationInWindow, from: nil)
        band.frame = NSRect(x: min(start.x, end.x), y: min(start.y, end.y),
                            width: max(1, abs(end.x - start.x)), height: max(1, abs(end.y - start.y)))
        if band.superview == nil { document.addSubview(band) }
        select(bandBase + tiles.filter { $0.frame.intersects(band.frame) })
    }

    fileprivate func endBand() {
        band.removeFromSuperview()
        bandStart = nil
        bandBase = []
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
