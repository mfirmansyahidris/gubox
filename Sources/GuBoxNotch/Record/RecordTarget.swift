import AppKit
import GuBoxKit

/// What a recording is of, as picked in the notch.
enum RecordSource: String, CaseIterable {
    case area, window, screen

    var title: String {
        switch self {
        case .area: L10n.Recorder.area
        case .window: L10n.Recorder.window
        case .screen: L10n.Recorder.screen
        }
    }

    var symbol: String {
        switch self {
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        }
    }
}

/// Exactly what to record, once it is chosen on the screen.
enum RecordTarget {
    case screen(NSScreen)
    /// A part of a screen, in points from its top left corner.
    case area(CGRect, on: NSScreen)
    case window(CGWindowID)

    /// The smallest side, in points, that can be recorded.
    static let smallest: CGFloat = 64

    /// The size of the video: video needs even sizes.
    static func pixels(of size: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
        (Int(size.width * scale) / 2 * 2, Int(size.height * scale) / 2 * 2)
    }
}

/// A window that can be recorded.
struct PickableWindow: Equatable {
    let id: CGWindowID
    let owner: pid_t
    let app: String
    let title: String
    /// In points from the top left corner of the main screen.
    let frame: CGRect

    /// "Safari: guBOX", or the app alone when the window has no name of its own.
    var name: String { title.isEmpty || title == app ? app : "\(app): \(title)" }

    /// The windows on the screen, the front one first, those behind others too. macOS gives
    /// their titles only with the Screen Recording permission.
    static func onScreen() -> [PickableWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[String: Any]] ?? []).compactMap(PickableWindow.init).filter {
            // Not those of services without a window to see.
            NSRunningApplication(processIdentifier: $0.owner).map { $0.activationPolicy != .prohibited } ?? false
        }
    }

    /// Nil for what isn't an app's window (the Dock, menus, the notch) and for tiny ones.
    init?(_ info: [String: Any]) {
        guard info[kCGWindowLayer as String] as? Int == 0,
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let id = info[kCGWindowNumber as String] as? NSNumber,
              let owner = info[kCGWindowOwnerPID as String] as? NSNumber,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              min(frame.width, frame.height) >= RecordTarget.smallest else { return nil }
        self.id = id.uint32Value
        self.owner = owner.int32Value
        self.frame = frame
        app = info[kCGWindowOwnerName as String] as? String ?? ""
        title = info[kCGWindowName as String] as? String ?? ""
    }

    /// The windows for each screen: those mostly on it.
    static func split(_ windows: [PickableWindow], over screens: [CGRect]) -> [[PickableWindow]] {
        var shares = screens.map { _ in [PickableWindow]() }
        for window in windows {
            let parts = screens.map { screen in
                let part = screen.intersection(window.frame)
                return part.isNull ? 0 : part.width * part.height
            }
            if let most = parts.indices.max(by: { parts[$0] < parts[$1] }), parts[most] > 0 { shares[most].append(window) }
        }
        return shares
    }
}
