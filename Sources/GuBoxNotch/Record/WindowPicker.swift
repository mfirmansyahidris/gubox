import AppKit
import GuBoxKit
import ScreenCaptureKit

/// Every window of a screen side by side over the dimmed screen, those behind others too: a
/// click records one.
@MainActor
final class WindowPickerView: NSView {
    private static let labelHeight: CGFloat = 32
    private static let widest: CGFloat = 360
    /// A card's picture is this much wider than high.
    private static let shape: CGFloat = 1.6

    let cards: [WindowCard]

    init(_ windows: [PickableWindow], on size: CGSize, scale: CGFloat, onPick: @escaping (RecordTarget) -> Void) {
        cards = zip(windows, Self.frames(for: windows.count, in: size)).map { window, frame in
            WindowCard(window, frame: frame, pictureHeight: frame.height - Self.labelHeight, scale: scale) { onPick(.window(window.id)) }
        }
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        cards.forEach(addSubview)
        let hint = PickerTag()
        hint.text = windows.isEmpty ? L10n.Recorder.noWindows : L10n.Recorder.windowHint
        hint.setFrameOrigin(NSPoint(x: (size.width - hint.frame.width) / 2, y: size.height - 90))
        addSubview(hint)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Where the cards go, from the top left: as large as they fit, in rows in the middle.
    static func frames(for count: Int, in size: CGSize) -> [CGRect] {
        guard count > 0 else { return [] }
        // Clear of the menu bar and of the hint.
        let area = CGRect(x: 60, y: 70, width: size.width - 120, height: size.height - 190)
        let gap = CGSize(width: 32, height: 26)
        var best = (width: CGFloat(0), empty: Int.max, columns: 1)
        for columns in 1...count {
            let rows = (count + columns - 1) / columns, across = CGFloat(columns), down = CGFloat(rows)
            let width = min((area.width - gap.width * (across - 1)) / across,
                            ((area.height - gap.height * (down - 1)) / down - labelHeight) * shape, widest)
            let empty = rows * columns - count
            // As large in more than one way: the fullest rows.
            if width > best.width || width == best.width && empty <= best.empty { best = (width, empty, columns) }
        }
        let card = CGSize(width: floor(best.width), height: floor(best.width / shape) + labelHeight)
        let rows = (count + best.columns - 1) / best.columns
        let top = area.midY - (CGFloat(rows) * (card.height + gap.height) - gap.height) / 2
        return (0..<count).map { index in
            let row = index / best.columns, inRow = min(best.columns, count - row * best.columns)
            let left = area.midX - (CGFloat(inRow) * (card.width + gap.width) - gap.width) / 2
            return CGRect(x: round(left + CGFloat(index % best.columns) * (card.width + gap.width)),
                          y: round(top + CGFloat(row) * (card.height + gap.height)), width: card.width, height: card.height)
        }
    }

    /// Takes a small picture of each window, the front ones first.
    func loadPictures() {
        guard !cards.isEmpty else { return }
        Task { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            for card in self?.cards ?? [] {
                guard let window = content.windows.first(where: { $0.windowID == card.windowID }) else { continue }
                let setup = SCStreamConfiguration()
                (setup.width, setup.height) = card.pixels
                setup.ignoreShadowsSingleWindow = true
                setup.showsCursor = false
                let filter = SCContentFilter(desktopIndependentWindow: window)
                Task { [weak card] in
                    if let picture = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: setup) {
                        card?.show(picture)
                    }
                }
            }
        }
    }
}

/// A window's picture over its app's icon and its name, in a coloured edge under the pointer.
final class WindowCard: ClosureButton {
    let windowID: CGWindowID
    /// The size of the picture, in pixels.
    let pixels: (width: Int, height: Int)
    private let picture = CALayer()
    private let edge = CALayer()
    private let label: NSTextField

    init(_ window: PickableWindow, frame: CGRect, pictureHeight: CGFloat, scale: CGFloat, handler: @escaping () -> Void) {
        windowID = window.id
        // The window's own shape, inside the card's.
        let fit = min(frame.width / window.frame.width, pictureHeight / window.frame.height)
        let size = CGSize(width: round(window.frame.width * fit), height: round(window.frame.height * fit))
        pixels = (max(1, Int(size.width * scale)), max(1, Int(size.height * scale)))
        label = IslandUI.label(window.name, size: 13, color: IslandUI.primary)
        super.init(handler: handler)
        self.frame = frame
        title = ""
        isBordered = false
        wantsLayer = true
        setAccessibilityLabel(window.name)

        picture.frame = CGRect(x: round((frame.width - size.width) / 2), y: round((pictureHeight - size.height) / 2),
                               width: size.width, height: size.height)
        picture.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        picture.cornerRadius = 7
        picture.masksToBounds = true
        edge.frame = picture.frame.insetBy(dx: -5, dy: -5)
        edge.cornerRadius = 11
        edge.borderColor = IslandUI.chosen.cgColor
        edge.borderWidth = 3
        edge.isHidden = true
        layer?.addSublayer(picture)
        layer?.addSublayer(edge)

        let icon = NSImageView(image: NSRunningApplication(processIdentifier: window.owner)?.icon ?? NSImage())
        label.translatesAutoresizingMaskIntoConstraints = true
        label.sizeToFit()
        let width = min(ceil(label.frame.width), frame.width - 24), left = round((frame.width - width - 24) / 2)
        icon.frame = CGRect(x: left, y: pictureHeight + 11, width: 18, height: 18)
        label.frame = CGRect(x: left + 24, y: pictureHeight + 20 - label.frame.height / 2, width: width, height: label.frame.height)
        addSubview(icon)
        addSubview(label)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) {
        picture.backgroundColor = nil
        picture.contents = image
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Clicks on the icon and the name are the card's.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseEntered(with event: NSEvent) { point(at: true) }
    override func mouseExited(with event: NSEvent) { point(at: false) }

    func point(at isPointedAt: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.isHidden = !isPointedAt
        CATransaction.commit()
    }
}
