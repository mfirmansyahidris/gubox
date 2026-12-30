import AppKit
import AVFoundation
import GuBoxKit

/// The phone's screen in a window of its own. Only to look at.
@MainActor
final class ScreenWindow: NSObject, NSWindowDelegate {
    private let phone: String, closed: () -> Void, saved: (URL) -> Void
    private let window: NSWindow
    private let picture = PictureView()
    private let waiting = NSTextField(labelWithString: L10n.Android.screenWaiting)
    private let queue = DispatchQueue(label: "guBOX screen", qos: .userInteractive)
    private var video: ScreenVideo?
    private var heard = Date()
    private var timer: Timer?
    private var pin: NSButton?, save: NSButton?

    /// `closed`: by the user. `saved`: a picture of the screen.
    init(phone: String, closed: @escaping () -> Void, saved: @escaping (URL) -> Void) {
        (self.phone, self.closed, self.saved) = (phone, closed, saved)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        super.init()
        window.title = phone
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.backgroundColor = .black
        window.contentView = picture
        addButtons()
        waiting.textColor = .white
        waiting.drawsBackground = true
        waiting.backgroundColor = .black.withAlphaComponent(0.7)
        waiting.isHidden = true
        waiting.translatesAutoresizingMaskIntoConstraints = false
        picture.addSubview(waiting)
        NSLayoutConstraint.activate([waiting.centerXAnchor.constraint(equalTo: picture.centerXAnchor), waiting.centerYAnchor.constraint(equalTo: picture.centerYAnchor)])
        video = ScreenVideo { [weak self] image in
            nonisolated(unsafe) let image = image
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(image) } }
        }
        timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.waiting.isHidden = self.heard.timeIntervalSinceNow > -4
            }
        }
        timer?.tolerance = 0.5
    }

    func take(_ piece: LinkScreen) {
        heard = Date()
        waiting.isHidden = true
        queue.async { [video] in
            switch piece {
            case .setup(let data): video?.take(setup: data)
            case .picture(let data): video?.take(picture: data)
            default: break
            }
        }
    }

    /// Without asking the phone to stop: it did.
    func close() {
        window.delegate = nil
        window.close()
        end()
    }

    func windowWillClose(_ notification: Notification) {
        end()
        closed()
    }

    private func end() {
        timer?.invalidate()
        queue.async { [video] in video?.close() }
        video = nil
        // AppKit may keep the window for a while.
        picture.clear()
    }

    private func show(_ image: CVPixelBuffer) {
        guard video != nil else { return }
        let size = NSSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        if size != picture.size { fit(size) }
        picture.show(image)
        // Not over what the user is typing in.
        if !window.isVisible, !window.isMiniaturized { window.orderFrontRegardless() }
    }

    /// As large as before when the phone is turned.
    private func fit(_ size: NSSize) {
        let isNew = picture.size == .zero, room = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        picture.size = size
        let longest = isNew ? min(room.height * 0.75, 800) : max(picture.frame.width, picture.frame.height)
        var scale = longest / max(size.width, size.height)
        scale = min(scale, room.width * 0.95 / size.width, (room.height - 40) / size.height)
        let content = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        window.contentAspectRatio = size
        window.contentMinSize = NSSize(width: max(180, 180 * size.width / size.height), height: max(180, 180 * size.height / size.width))
        guard !window.styleMask.contains(.fullScreen) else { return }
        let center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        window.setContentSize(content)
        if isNew { return window.center() }
        var frame = window.frame
        frame.origin = NSPoint(x: min(max(center.x - frame.width / 2, room.minX), room.maxX - frame.width), y: min(max(center.y - frame.height / 2, room.minY), room.maxY - frame.height))
        window.setFrame(frame, display: true)
    }

    // MARK: - The buttons

    private func addButtons() {
        let pin = button("pin", L10n.Android.screenPin, #selector(togglePin)), save = button("camera", L10n.Android.screenSave, #selector(savePicture))
        let row = NSStackView(views: [pin, save])
        row.spacing = 2
        row.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 6)
        row.frame.size = NSSize(width: 64, height: 28)
        let side = NSTitlebarAccessoryViewController()
        side.view = row
        side.layoutAttribute = .right
        window.addTitlebarAccessoryViewController(side)
        (self.pin, self.save) = (pin, save)
    }

    private func button(_ symbol: String, _ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)!, target: self, action: action)
        button.isBordered = false
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    @objc private func togglePin() {
        let isPinned = window.level != .floating
        window.level = isPinned ? .floating : .normal
        pin?.image = NSImage(systemSymbolName: isPinned ? "pin.fill" : "pin", accessibilityDescription: L10n.Android.screenPin)
        pin?.contentTintColor = isPinned ? .controlAccentColor : nil
        pin?.setAccessibilityValue(isPinned ? 1 : 0)
    }

    @objc private func savePicture() {
        guard let last = picture.last else { return }
        nonisolated(unsafe) let image = last
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = IncomingFiles.safe("\(phone) \(time.string(from: Date())).png")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let draft = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            guard let data = ScreenVideo.png(image), (try? data.write(to: draft)) != nil,
                  let file = KeptFiles.move(draft, to: .downloadsDirectory, as: name) else { return DispatchQueue.main.async { NSSound.beep() } }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.didSave(file) } }
        }
    }

    private func didSave(_ file: URL) {
        saved(file)
        save?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: L10n.Android.screenSave)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.save?.image = NSImage(systemSymbolName: "camera", accessibilityDescription: L10n.Android.screenSave)
        }
    }
}

private final class PictureView: NSView {
    private let pictures = AVSampleBufferDisplayLayer()
    private(set) var last: CVPixelBuffer?
    var size = NSSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .black
        pictures.videoGravity = .resizeAspect
        layer?.addSublayer(pictures)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pictures.frame = bounds
        CATransaction.commit()
    }

    func clear() {
        last = nil
        pictures.flushAndRemoveImage()
    }

    func show(_ image: CVPixelBuffer) {
        last = image
        var format: CMVideoFormatDescription?, sample: CMSampleBuffer?, timing = CMSampleTimingInfo.invalid
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &format)
        guard let format, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { return }
        if let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            all.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        // Such as after the Mac slept.
        if pictures.status == .failed { pictures.flush() }
        pictures.enqueue(sample)
    }
}
