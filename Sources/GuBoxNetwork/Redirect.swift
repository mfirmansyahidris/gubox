import Darwin
import Foundation

/// Sends the Mac's new HTTPS connections to the relay with macOS's own packet filter (pf),
/// for as long as this object is alive and well. macOS asks for the administrator password.
///
/// The part that runs as administrator only adds the rules, waits, and removes them. It
/// waits on a pipe that this app holds open, so the rules also go when the app stops,
/// crashes or is killed, and after ten seconds when it hangs. No file on the Mac is changed.
public final class Redirect {
    public enum Failure: Error {
        case cancelled, failed(String)
        public var isCancelled: Bool { if case .cancelled = self { true } else { false } }
    }

    /// Called on any thread if the rules went away without `stop()`.
    public var onLost: (() -> Void)?

    private let folder: URL
    private var life: Int32 = -1, ready: Int32 = -1
    private let process = Process()
    private let lock = NSLock()
    private var isStopping = false, isActive = false

    /// `folder` must be private to the user.
    init(folder: URL) { self.folder = folder }

    /// Rules in a group of their own. Programs of the administrator user stay out of it:
    /// a VPN's own connection must not pass through itself.
    static func rules(port: UInt16) -> String {
        let own = "\(ConnectionRelay.ownPorts.lowerBound):\(ConnectionRelay.ownPorts.upperBound)", to = ConnectionRelay.target
        return """
        rdr on lo0 inet proto tcp from any to ! 127.0.0.0/8 port \(to) -> 127.0.0.1 port \(port)
        pass in quick on lo0 reply-to (lo0 127.0.0.1) inet proto tcp from any to 127.0.0.1 port \(port) keep state
        pass out quick inet proto tcp from any port \(own) to any port \(to) keep state
        pass out quick route-to (lo0 127.0.0.1) inet proto tcp from any to ! 127.0.0.0/8 port \(to) user > 0 flags S/SA keep state
        block return out quick inet proto udp from any to ! 127.0.0.0/8 port \(to) user > 0
        block return out quick inet6 proto tcp from any to ! ::1 port \(to) user > 0 flags S/SA
        block return out quick inet6 proto udp from any to ! ::1 port \(to) user > 0
        """
    }

    /// Runs as administrator. Reads the two pipes, writes no file.
    static func script(port: UInt16, life: String, ready: String, app: pid_t) -> String {
        """
        PATH=/usr/bin:/bin:/usr/sbin:/sbin; A=com.apple/gubox-network; T=; R=
        kill -0 \(app) || exit 1
        exec 3< \(Recording.quoted(life)) || exit 1
        undo() { pfctl -a "$A" -F all; [ -n "$T" ] && pfctl -X "$T"; [ -n "$R" ] && kill "$R"; }
        trap 'undo >/dev/null 2>&1' EXIT
        trap 'exit 0' HUP INT TERM
        T=$(pfctl -E 2>&1 | sed -n 's/^Token : //p')
        printf '%s\\n' \(Recording.quoted(rules(port: port))) | pfctl -a "$A" -f - >/dev/null 2>&1 || { echo 'pf refused them.' >&2; exit 2; }
        cat \(Recording.quoted(ready)) >/dev/null 2>&1 & R=$!
        while IFS= read -r -n 1 -t 10 -u 3 _; do :; done
        exit 0
        """
    }

    /// Runs its argument as administrator; macOS shows the password dialog.
    static let launcher = """
        on run argv
        do shell script (item 1 of argv) with prompt "guBOX wants to redirect HTTPS connections while it records." with administrator privileges
        end run
        """

    func start(port: UInt16) async throws {
        let lifePath = folder.appending(path: "life").path, readyPath = folder.appending(path: "ready").path
        for path in [lifePath, readyPath] where mkfifo(path, 0o600) != 0 { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        life = open(lifePath, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        guard life >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }

        let script = Self.script(port: port, life: lifePath, ready: readyPath, app: getpid())
        let command = "exec /bin/bash -c " + Recording.quoted(script)
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", Self.launcher, command]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in self?.scriptEnded() }
        try process.run()

        // The rules are in place once the script starts reading the second pipe.
        while process.isRunning {
            ready = open(readyPath, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
            if ready >= 0 {
                _ = fcntl(ready, F_SETNOSIGPIPE, 1)
                lock.withLock { isActive = true }
                if process.isRunning { return }
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        lock.withLock { isActive = false }
        process.waitUntilExit()
        let text = String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        closePipes()
        throw text.contains("-128") ? Failure.cancelled : Failure.failed(text)
    }

    /// Tells the script that the relay still works.
    func beat() {
        lock.withLock { if life >= 0 { _ = write(life, ".", 1) } }
    }

    /// Removes the rules. Returns once new connections go directly again.
    public func stop() {
        let wasActive = lock.withLock {
            defer { (isStopping, isActive) = (true, false) }
            if life >= 0 { close(life) }
            life = -1
            return isActive
        }
        if wasActive {
            // The script stops reading the second pipe right after removing the rules.
            for _ in 0..<150 where write(ready, ".", 1) == 1 || errno == EAGAIN { usleep(20_000) }
        } else if process.isRunning { process.terminate() }   // closes the password dialog
        closePipes()
    }

    private func scriptEnded() {
        let isLost = lock.withLock { isActive && !isStopping }
        if isLost { onLost?() }
    }

    private func closePipes() {
        lock.withLock {
            for descriptor in [life, ready] where descriptor >= 0 { close(descriptor) }
            (life, ready) = (-1, -1)
        }
    }
}

/// One recording of the whole Mac: the relay and the rules that send connections to it.
public final class MacRecording: @unchecked Sendable {
    public let relay = ConnectionRelay()
    public let redirect: Redirect
    private let folder: URL

    public init() {
        folder = Recording.newFolder()
        redirect = Redirect(folder: folder)
        relay.onBeat = { [weak redirect] in redirect?.beat() }
    }

    public func start() async throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try relay.start()
            try await redirect.start(port: relay.port)
        } catch {
            stop()
            throw error
        }
    }

    /// First the rules, so new connections go directly, then what still passes through.
    public func stop() {
        redirect.stop()
        relay.stop()
        try? FileManager.default.removeItem(at: folder)
    }
}
