import AppKit
import GuBoxKit
import SwiftTerm

/// Your login shell. It keeps running while the island is closed; `exit` ends it and the
/// next time the tab shows a new one starts.
@MainActor
final class TerminalContent: NSObject, IslandContent, LocalProcessTerminalViewDelegate {
    let view = NSView()
    private var terminal: LocalProcessTerminalView?
    private var settings: IslandSettings
    /// The shell exited; the island closes.
    var onExit: (() -> Void)?

    init(settings: IslandSettings) {
        self.settings = settings
        super.init()
    }

    var firstResponder: NSResponder? { terminal }

    func apply(_ settings: IslandSettings) {
        let fontChanged = settings.terminalFontSize != self.settings.terminalFontSize
        self.settings = settings
        if fontChanged { terminal?.font = font }
        terminal?.nativeBackgroundColor = settings.color.nsColor
    }

    func willShow() {
        guard terminal == nil else { return }
        var options = TerminalOptions.default
        options.scrollback = settings.terminalScrollback
        let terminal = LocalProcessTerminalView(frame: view.bounds, font: font, options: options)
        terminal.nativeForegroundColor = NSColor(white: 0.9, alpha: 1)
        terminal.nativeBackgroundColor = settings.color.nsColor
        terminal.processDelegate = self
        terminal.autoresizingMask = [.width, .height]
        view.addSubview(terminal)
        self.terminal = terminal

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let loginName = "-" + (shell as NSString).lastPathComponent
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.append("LANG=en_US.UTF-8")
        terminal.startProcess(executable: shell, args: [], environment: environment,
                              execName: loginName, currentDirectory: NSHomeDirectory())
    }

    /// A command runs in it, not just the shell waiting for one.
    var isBusy: Bool {
        guard let process = terminal?.process, process.running else { return false }
        let group = tcgetpgrp(process.childfd)
        return group > 0 && group != process.shellPid
    }

    /// Ends the shell: the tab was switched off.
    func stop() {
        onExit = nil
        terminal?.terminate()
        terminal?.removeFromSuperview()
        terminal = nil
    }

    private var font: NSFont {
        .monospacedSystemFont(ofSize: settings.terminalFontSize, weight: .regular)
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            self.onExit?()
            // Drop the old terminal and its memory once the island has closed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self.terminal?.removeFromSuperview()
                self.terminal = nil
            }
        }
    }
}
