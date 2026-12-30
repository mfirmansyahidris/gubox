import Foundation
import GuBoxKit

/// Follows the phone from plugging in to unplugging: opens it, shows it in Finder, and lets go of
/// both. Everything happens on its own queue. Without a phone it only waits for USB to change.
public final class PhoneConnection: @unchecked Sendable {
    private let queue = DispatchQueue(label: "guBOX Android")
    private let report: @Sendable (AndroidStatus) -> Void
    /// A file didn't reach the phone. Called on any thread.
    private let unsent: @Sendable (String, AndroidUnsent.Reason, String?) -> Void
    private var watcher: USBWatcher?
    private var status = AndroidStatus() {
        didSet { if status != oldValue { report(status) } }
    }

    private var phone: FoundPhone?
    private var device: MTPDevice?
    private var files: PhoneFiles?
    private var server: DriveServer?
    /// Stays out of Finder until it is plugged in again.
    private var ejected: UInt64?
    private var showsInFinder: Bool
    private var isStopped = false
    private var nextCheck: DispatchWorkItem?
    /// How often in a row the phone stopped answering.
    private var losses = 0

    public init(showsInFinder: Bool, report: @escaping @Sendable (AndroidStatus) -> Void,
                unsent: @escaping @Sendable (String, AndroidUnsent.Reason, String?) -> Void) {
        self.showsInFinder = showsInFinder
        self.report = report
        self.unsent = unsent
    }

    public func start(after last: AndroidStatus) {
        queue.async { [self] in
            if let place = last.place { FinderDrive.removeLeftover(place) }
            report(status)
            watcher = USBWatcher(queue: queue) { [weak self] in self?.check(after: 0.5) }
            check()
        }
    }

    /// Before the helper quits. Waits until Finder let go of the phone.
    public func stop() {
        queue.sync {
            isStopped = true
            nextCheck?.cancel()
            watcher = nil
            let server = server
            letGo(force: true)
            server?.waitForUploads()
            status = AndroidStatus()
        }
    }

    public func setShowsInFinder(_ shows: Bool) {
        queue.async { [self] in
            guard shows != showsInFinder else { return }
            showsInFinder = shows
            if !shows, server != nil, !letGo(force: false) {
                status.ejectFailed = true
                return
            }
            if !shows { status.place = nil }
            phone = nil
            check()
        }
    }

    public func run(_ command: AndroidCommand) {
        queue.async { [self] in
            switch command {
            case .eject: eject()
            case .retry:
                phone = nil
                check()
            case .refresh: readSpace()
            // For `PhoneLink`.
            case .pair, .outbox: break
            }
        }
    }

    /// Ejected in Finder itself.
    public func wasUnmounted(_ place: String) {
        queue.async { [self] in
            // The news of an earlier drive can come late, when there is a new one in the same place.
            guard let server, status.place == place,
                  !FinderDrive.isShown(place, from: "http://127.0.0.1:\(server.port)/") else { return }
            eject()
        }
    }

    // MARK: - On the queue

    private func check(after seconds: TimeInterval = 0) {
        nextCheck?.cancel()
        let next = DispatchWorkItem { [weak self] in self?.checkNow() }
        nextCheck = next
        queue.asyncAfter(deadline: .now() + seconds, execute: next)
    }

    private func checkNow() {
        guard !isStopped else { return }
        let found = PhoneUSB.find()
        if found?.id != ejected { ejected = nil }
        if let phone, phone != found { letGo(force: true); self.phone = nil }
        guard let found, found.id != ejected else {
            status = AndroidStatus()
            return
        }
        guard phone == nil else { return unlockedYet() }
        phone = found
        status = AndroidStatus()
        status.name = found.name
        guard found.offersFiles else {
            status.phone = .locked
            return
        }
        do {
            let device = MTPDevice(try PhoneUSB.open(found))
            device.onLost = { [weak self] in self?.queue.async { self?.lost(device) } }
            self.device = device
            try device.open()
            unlockedYet()
        } catch PhoneError.inUse {
            status.phone = .inUse
        } catch {
            lost(device)
        }
    }

    /// Goes on once the phone shows its storage: after it was unlocked and set to File transfer.
    private func unlockedYet() {
        guard let device, files == nil else { return }
        guard let files = try? PhoneFiles(device), files.isUnlocked else {
            status.phone = .locked
            return check(after: 2)
        }
        self.files = files
        losses = 0
        status.phone = .ready
        readSpace()
        guard showsInFinder else {
            // Free for other apps, now that the page knows what to show.
            letGo(force: false)
            return
        }
        let server = DriveServer(files, name: phone?.name ?? "")
        do {
            server.onBroken = { [weak self] in self?.queue.async { self?.lost(device) } }
            server.onUnsent = unsent
            try server.start()
            self.server = server
            status.place = try FinderDrive.show(server)
        } catch {
            letGo(force: true)
            status.mountFailed = true
        }
    }

    private func readSpace() {
        guard let space = try? files?.space() else { return }
        (status.total, status.free) = space
    }

    private func eject() {
        guard let phone else { return }
        status.ejectFailed = false
        guard letGo(force: false) else {
            status.ejectFailed = true
            return
        }
        ejected = phone.id
        self.phone = nil
        status = AndroidStatus()
    }

    /// The phone stopped answering, and may still be plugged in.
    private func lost(_ device: MTPDevice?) {
        guard !isStopped, device === self.device else { return }
        letGo(force: true)
        losses += 1
        // Not forever: the user can try again, or plug it in again.
        guard losses < 4 else {
            losses = 0
            status.phone = .inUse
            return
        }
        phone = nil
        status = AndroidStatus()
        check(after: 2)
    }

    /// False when Finder keeps it because a file on it is open.
    @discardableResult
    private func letGo(force: Bool) -> Bool {
        if let place = status.place {
            // Its connections close once the drive is on its way out: earlier, a copy that breaks off
            // seems complete (`DriveServer.breakOff`); later, Finder's open questions hold this up.
            if force, let server { DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { server.stop() } }
            guard FinderDrive.remove(place, force: force) else { return false }
            status.place = nil
        }
        server?.stop()
        server = nil
        files = nil
        if let device {
            self.device = nil
            device.close()
        }
        return true
    }
}
