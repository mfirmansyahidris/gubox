import AppKit
import GuBoxKit

/// An alert another app or a script asks for:
/// `gubox://alert?title=Build%20finished&text=3%20min&icon=hammer&app=com.apple.Terminal&level=good`.
/// Only text to show. With `button=View%20log&open=https://…` it has a button; a web page opens
/// only when the user clicks that. Nothing in a link is ever run.
struct AlertLink: Equatable {
    var title: String
    var text = ""
    /// The name of an SF Symbol.
    var icon: String?
    /// The bundle ID of the app whose icon shows when there is no `icon`.
    var app: String?
    var level = Level.none
    /// The text of a button. It opens `page`, or brings the app that sent the alert to the front.
    var button: String?
    var page: URL?

    enum Level: String {
        case none, good, warning, critical

        var tone: NotchAlert.Tone {
            switch self {
            case .none: .neutral
            case .good: .good
            case .warning: .warning
            case .critical: .critical
            }
        }
    }

    static let maxTitle = 60
    static let maxText = 120
    static let maxButton = 20

    /// Nil without a title, or when it is another kind of link.
    init?(_ link: String) {
        guard let parts = URLComponents(string: link), parts.scheme?.lowercased() == "gubox",
              parts.host?.lowercased() == "alert" else { return nil }
        func value(_ name: String, _ limit: Int) -> String? {
            guard let raw = parts.queryItems?.first(where: { $0.name == name })?.value else { return nil }
            let text = Self.oneLine(raw)
            return text.isEmpty ? nil : text.count > limit ? text.prefix(limit - 1) + "…" : text
        }
        guard let title = value("title", Self.maxTitle) else { return nil }
        self.title = title
        text = value("text", Self.maxText) ?? ""
        icon = value("icon", 100)
        app = value("app", 200)
        button = value("button", Self.maxButton)
        page = parts.queryItems?.first { $0.name == "open" }?.value.flatMap(Self.page)
        level = value("level", 20).flatMap { Level(rawValue: $0.lowercased()) } ?? .none
    }

    /// Web pages only. One with a name or password in it can pass for another site.
    private static func page(_ text: String) -> URL? {
        guard text.count <= 2000, let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()),
              url.host()?.isEmpty == false, url.user() == nil, url.password() == nil else { return nil }
        return url
    }

    /// Without line breaks and characters that show nothing or turn the text around.
    private static func oneLine(_ text: String) -> String {
        let shown = text.unicodeScalars.map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: " "
            default: Character(scalar)
            }
        }
        return String(String.UnicodeScalarView(shown.flatMap(\.unicodeScalars).filter { !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) }))
            .split(separator: " ").joined(separator: " ")
    }

    /// `sender`: the process the link came from.
    @MainActor
    func alert(sender: pid_t?) -> NotchAlert {
        let source = app.flatMap(NSWorkspace.shared.urlForApplication(withBundleIdentifier:)) ?? sender.flatMap(Self.app(ofProcess:))
        var alert = NotchAlert(symbol: "bell.fill", title: title, value: "", detail: text, tone: level.tone, short: title)
        if let icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil {
            alert.symbol = icon
        } else {
            alert.image = source.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        if let button, let action = page.map(NotchAlert.Button.Action.page) ?? source.map(NotchAlert.Button.Action.app) {
            alert.add(.init(title: button, action: action))
        }
        return alert
    }

    /// The app a process is, or was started by. `open` in a script is gone before
    /// the link arrives, so then there is none.
    @MainActor
    private static func app(ofProcess pid: pid_t) -> URL? {
        var next = pid
        for _ in 0..<12 where next > 1 {
            if let app = NSRunningApplication(processIdentifier: next), app.bundleIdentifier != nil { return app.bundleURL }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(next, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            next = pid_t(info.pbi_ppid)
        }
        return nil
    }
}

/// Lets a few alerts through each minute, so that no app can fill the notch with them.
struct AlertLimit {
    static let perMinute = 10
    private var times: [Date] = []

    mutating func allows(at now: Date = Date()) -> Bool {
        times.removeAll { now.timeIntervalSince($0) >= 60 }
        guard times.count < Self.perMinute else { return false }
        times.append(now)
        return true
    }
}
