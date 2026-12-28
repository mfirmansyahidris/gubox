import AppKit
import GuBoxKit

/// A question that grows out of the notch and stays until it is answered: a symbol, a
/// title and a line of text, and below them a list of apps, a checkbox and buttons.
@MainActor
final class NotchCard: NSPanel {
    /// The closed notch in screen coordinates, and the island's look.
    struct Place {
        let notch: NSRect
        /// Where the card can be, from left to right.
        let room: ClosedRange<CGFloat>
        let color: NSColor
        let radius: CGFloat
        let ear: CGFloat
        /// The most the card may take below the notch: the panel's own window height.
        let tallest: CGFloat
    }

    struct Choice {
        let title: String
        let isDestructive: Bool
        let action: @MainActor () -> Void

        init(_ title: String, isDestructive: Bool = false, action: @escaping @MainActor () -> Void) {
            self.title = title
            self.isDestructive = isDestructive
            self.action = action
        }
    }

    struct AppRow {
        let symbol: String
        let name: String
    }

    struct Content {
        var symbol: String
        var tone: NotchAlert.Tone
        var title: String
        var detail: String
        var apps: [AppRow] = []
        /// A checkbox, off at first.
        var option: String?
        var buttons: [Choice] = []
    }

    private let place: Place
    private let fill = CAShapeLayer()
    private var body: NSStackView?
    private var option: NSButton?
    private var buttons: [CardButton] = []
    private var list: NSScrollView?
    private var listHeight: NSLayoutConstraint?

    private static let width: CGFloat = 430
    private static let inset: CGFloat = 20
    /// What NSButton itself leaves between its image and title.
    private static let titleGap: CGFloat = 4
    /// Room round the shape inside the window, for its spring.
    private static let room: CGFloat = 24
    /// The list never gets shorter than this, about two rows, however low the limit.
    private static let shortestList: CGFloat = 60

    init(_ place: Place) {
        self.place = place
        let side = Self.room + place.ear
        let window = place.notch.union(Self.open(place)).insetBy(dx: -side, dy: 0), width = window.width
        let height = place.notch.height + max(place.tallest, 260) + Self.room
        super.init(
            contentRect: NSRect(x: window.minX, y: place.notch.maxY - height, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        let root = NSView(frame: NSRect(origin: .zero, size: NSSize(width: width, height: height)))
        root.wantsLayer = true
        fill.fillColor = place.color.cgColor
        fill.path = path(closed)
        root.layer?.addSublayer(fill)
        contentView = root
    }

    var isOptionOn: Bool { option?.state == .on }

    private var closed: NSRect {
        let bounds = contentView?.bounds ?? NSRect(origin: .zero, size: frame.size)
        return NSRect(x: place.notch.minX - frame.minX, y: bounds.maxY - place.notch.height,
                      width: place.notch.width, height: place.notch.height)
    }

    /// The card's place on the screen, as wide as it is but only one notch high.
    private static func open(_ place: Place) -> NSRect {
        let width = max(width, place.notch.width)
        return NSRect(x: place.notch.midX - width / 2, y: place.notch.minY, width: width, height: place.notch.height)
            .moved(into: place.room)
    }

    private func path(_ rect: NSRect) -> CGPath {
        NotchOutline.path(rect, radius: rect == closed ? place.radius : max(place.radius, 18), ear: place.ear)
    }

    /// Shows `content` in place of what the card shows now.
    func show(_ content: Content) {
        guard let root = contentView else { return }
        let open = Self.open(place).offsetBy(dx: -frame.minX, dy: 0)
        body?.removeFromSuperview()
        let body = makeBody(content)
        self.body = body
        body.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(body)
        NSLayoutConstraint.activate([
            body.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.inset),
            body.centerXAnchor.constraint(equalTo: root.leadingAnchor, constant: open.midX),
            body.topAnchor.constraint(equalTo: root.topAnchor, constant: place.notch.height + 10)
        ])
        root.layoutSubtreeIfNeeded()
        // Too tall for the limit: the list gives way and scrolls, the rest stays in sight.
        let excess = 10 + body.fittingSize.height + 30 - place.tallest
        if excess > 0, let listHeight {
            listHeight.constant = cut(max(Self.shortestList, listHeight.constant - excess))
            root.layoutSubtreeIfNeeded()
            list?.flashScrollers()
        }
        let height = place.notch.height + 10 + body.fittingSize.height + 30
        orderFrontRegardless()
        AlertBanner.morph([fill], to: path(NSRect(
            x: open.minX, y: closed.maxY - height, width: open.width, height: height)), spring: true)
        body.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            body.animator().alphaValue = 1
        }
    }

    /// Back into the notch, then gone.
    func hide(completion: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            body?.animator().alphaValue = 0
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                AlertBanner.vanish(self.fill, in: self.closed, ear: self.place.ear, while: { true }) {
                    self.orderOut(nil)
                    completion()
                }
            }
        }
        AlertBanner.morph([fill], to: path(closed), spring: false)
        CATransaction.commit()
    }

    /// While the answer is carried out: the first button says so, and nothing can be pressed.
    func setBusy(_ title: String) {
        option?.isEnabled = false
        buttons.first?.setLabel(title)
        buttons.forEach { $0.isEnabled = false }
    }

    // MARK: Content

    private func makeBody(_ content: Content) -> NSStackView {
        let icon = symbol(content.symbol, size: 17, color: content.tone.color)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let title = text(content.title, font: .systemFont(ofSize: 14, weight: .medium), color: .white)
        let texts = column([
            title,
            text(content.detail, font: .systemFont(ofSize: 12), color: NSColor(white: 0.7, alpha: 1))
        ], spacing: 5)
        let details = column([texts], spacing: 12)

        list = nil
        listHeight = nil
        if !content.apps.isEmpty {
            let rows = column(content.apps.map { app in
                let name = text(app.name, font: .systemFont(ofSize: 13), color: .white)
                let mark = symbol(app.symbol, size: 13, color: NSColor.white.withAlphaComponent(0.7))
                mark.widthAnchor.constraint(equalToConstant: 20).isActive = true
                return row([mark, name], spacing: 8)
            }, spacing: 12)
            details.addArrangedSubview(scrolling(rows))
        }
        option = content.option.map { title in
            // Not the standard checkbox: unticked, it can hardly be seen on black.
            let box = NSButton(title: title, image: checkmark("square"), target: nil, action: nil)
            box.setButtonType(.toggle)
            box.alternateImage = checkmark("checkmark.square.fill")
            box.isBordered = false
            box.imagePosition = .imageLeading
            box.imageHugsTitle = true
            box.contentTintColor = .white
            box.attributedTitle = NSAttributedString(string: title, attributes: [
                .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12)
            ])
            if let list { details.setCustomSpacing(18, after: list) }
            details.addArrangedSubview(box)
            return box
        }
        // The symbol sits on the title's line, whatever its shape.
        let head = NSView()
        for view in [icon, details] {
            view.translatesAutoresizingMaskIntoConstraints = false
            head.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: title.centerYAnchor, constant: 2),
            details.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            details.trailingAnchor.constraint(equalTo: head.trailingAnchor),
            details.topAnchor.constraint(equalTo: head.topAnchor),
            details.bottomAnchor.constraint(equalTo: head.bottomAnchor)
        ])
        let body = column([head], spacing: 18)
        buttons = content.buttons.map(CardButton.init)
        if !buttons.isEmpty {
            // In line with the text: past the symbol (22) and its gap (10).
            let actions = row(buttons, spacing: 8)
            actions.edgeInsets.left = 32
            body.addArrangedSubview(actions)
        }
        return body
    }

    /// The height at or below `height` that shows half of the last row, so it is clear
    /// that the list goes on.
    private func cut(_ height: CGFloat) -> CGFloat {
        guard let rows = list?.documentView?.subviews.first as? NSStackView,
              let row = rows.arrangedSubviews.first?.fittingSize.height else { return height }
        let step = row + rows.spacing
        return floor((height - row / 2) / step) * step + row / 2
    }

    /// `rows` in a view that scrolls once it is made shorter than they are.
    private func scrolling(_ rows: NSStackView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .none
        let page = TopDownView()
        page.translatesAutoresizingMaskIntoConstraints = false
        rows.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(rows)
        scroll.documentView = page
        let height = scroll.heightAnchor.constraint(equalToConstant: ceil(rows.fittingSize.height))
        NSLayoutConstraint.activate([
            height,
            scroll.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.inset - 32),
            page.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            rows.topAnchor.constraint(equalTo: page.topAnchor),
            rows.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            rows.bottomAnchor.constraint(equalTo: page.bottomAnchor)
        ])
        list = scroll
        listHeight = height
        return scroll
    }

    private func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func row(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.spacing = spacing
        return stack
    }

    private func text(_ string: String, font: NSFont, color: NSColor) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: string)
        field.font = font
        field.textColor = color
        field.isSelectable = false
        field.preferredMaxLayoutWidth = Self.width - 2 * Self.inset - 32
        return field
    }

    /// The box centred in the rows' icon column (20), then their gap (8), so the option's
    /// text lines up with the names above it.
    private func checkmark(_ name: String) -> NSImage {
        let box = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!
        let size = NSSize(width: 28 - Self.titleGap, height: box.size.height)
        let image = NSImage(size: size, flipped: false) { _ in
            box.draw(in: NSRect(x: (20 - box.size.width) / 2, y: 0, width: box.size.width, height: box.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
        view.contentTintColor = color
        return view
    }
}

/// Lays out from the top, so a list starts at its first row.
private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}

/// A filled button, red when it removes something; lighter under the pointer.
private final class CardButton: NSButton {
    private let choice: NotchCard.Choice
    private var base: NSColor {
        choice.isDestructive ? NSColor(srgbRed: 0.64, green: 0.18, blue: 0.18, alpha: 1) : NSColor(white: 0.19, alpha: 1)
    }

    func setLabel(_ label: String) {
        attributedTitle = NSAttributedString(string: label, attributes: [
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12, weight: .medium)
        ])
        invalidateIntrinsicContentSize()
    }

    init(_ choice: NotchCard.Choice) {
        self.choice = choice
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = base.cgColor
        target = self
        action = #selector(pressed)
        setLabel(choice.title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(attributedTitle.size().width) + 24, height: 28)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func pressed() { choice.action() }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        layer?.backgroundColor = base.blended(withFraction: 0.15, of: .white)?.cgColor
    }

    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = base.cgColor }
}
