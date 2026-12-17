import Foundation
import LookoutCore
import Network
import Observation

/// Samples every system metric on one shared timer and keeps a short history for graphs.
/// Runs only between `start()` and `stop()`, so a closed window costs no CPU.
@MainActor
@Observable
public final class SystemMonitor {
    public static let historyLength = 60

    public private(set) var cpu = CPUUsage.zero
    public private(set) var memory: MemoryUsage?
    public private(set) var network = NetworkThroughput.zero
    public private(set) var disk: DiskUsage?
    public private(set) var appMemoryFootprint: UInt64?
    public private(set) var uptime: TimeInterval = SystemInfoReader.uptime
    public private(set) var thermalState = ProcessInfo.processInfo.thermalState

    public private(set) var cpuHistory = History<Double>(capacity: historyLength)
    public private(set) var memoryHistory = History<Double>(capacity: historyLength)
    /// Swap in use, in bytes.
    public private(set) var swapHistory = History<Double>(capacity: historyLength)
    public private(set) var downloadHistory = History<Double>(capacity: historyLength)
    public private(set) var uploadHistory = History<Double>(capacity: historyLength)
    public private(set) var diskReadHistory = History<Double>(capacity: historyLength)
    public private(set) var diskWriteHistory = History<Double>(capacity: historyLength)
    /// Full-ring speeds. Network: at least 2 MB/s, raised by the fastest speed on the
    /// current network, capped at its link speed, and reset when the network changes.
    /// Disk: at least 5 MB/s, raised by the fastest speed in the last minute.
    public private(set) var networkScale = RateScale(floor: 2_000_000, memory: nil)
    public private(set) var diskScale = RateScale(floor: 5_000_000, memory: 60)
    /// Latest reading per requested sensor group, in °C.
    public private(set) var temperatures: [TemperatureSensor: Double] = [:]
    public private(set) var temperatureHistories: [TemperatureSensor: History<Double>] = [:]

    public let info = SystemInfoReader.read()

    /// Time between samples. Takes effect from the next sample.
    @ObservationIgnored public var interval: Duration = .seconds(1)

    @ObservationIgnored private let cpuReader = CPUReader()
    @ObservationIgnored private let memoryReader = MemoryReader()
    @ObservationIgnored private let networkReader = NetworkReader()
    @ObservationIgnored private let diskReader = DiskReader()
    @ObservationIgnored private var samplingTask: Task<Void, Never>?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private lazy var temperatureReader = TemperatureReader()
    @ObservationIgnored private var lastTemperatureRead: ContinuousClock.Instant?

    /// Sensor groups to read. Empty (the default) costs nothing.
    @ObservationIgnored public var temperatureSensors: Set<TemperatureSensor> = [] {
        didSet { sensorsChanged(from: oldValue.union(panelTemperatureSensors)) }
    }

    /// Sensors an open panel asks for on top of `temperatureSensors`, kept apart so the
    /// menu bar's own list can change while the panel is open.
    @ObservationIgnored public var panelTemperatureSensors: Set<TemperatureSensor> = [] {
        didSet { sensorsChanged(from: temperatureSensors.union(oldValue)) }
    }

    private var activeSensors: Set<TemperatureSensor> { temperatureSensors.union(panelTemperatureSensors) }

    private func sensorsChanged(from old: Set<TemperatureSensor>) {
        let active = activeSensors
        guard active != old else { return }
        lastTemperatureRead = nil
        temperatures = temperatures.filter { active.contains($0.key) }
        temperatureHistories = temperatureHistories.filter { active.contains($0.key) }
    }

    /// Reading every sensor costs about 1 ms each, so temperatures are read at most this often.
    private static let temperatureInterval: Duration = .seconds(3)

    public init() {}

    public var isRunning: Bool { samplingTask != nil }

    public func start() {
        guard samplingTask == nil else { return }
        watchNetwork()
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.sample()
                try? await Task.sleep(for: self.interval, tolerance: .milliseconds(250))
            }
        }
    }

    public func stop() {
        samplingTask?.cancel()
        samplingTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    /// Resets the network scale when the network changes (Wi-Fi, cable, hotspot) and caps
    /// it at the new link speed. Needs no permission.
    private func watchNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            // A VPN tunnel ("other") rides on a physical link; use that link's speed.
            let link = path.availableInterfaces.first { $0.type != .other && $0.type != .loopback }
            let speed = link.flatMap { NetworkReader.linkSpeed(interface: $0.name) }
            Task { @MainActor [weak self] in
                self?.networkScale.reset()
                self?.networkScale.cap = speed
            }
        }
        monitor.start(queue: .global(qos: .utility))
        pathMonitor = monitor
    }

    private func sample() {
        if let cpu = cpuReader.read() {
            self.cpu = cpu
            cpuHistory.append(cpu.total)
        }
        if let memory = memoryReader.read() {
            self.memory = memory
            memoryHistory.append(memory.usedFraction)
            swapHistory.append(Double(memory.swapUsed))
        }
        if let network = networkReader.read() {
            self.network = network
            downloadHistory.append(network.downloadPerSecond)
            uploadHistory.append(network.uploadPerSecond)
            networkScale.add(max(network.downloadPerSecond, network.uploadPerSecond))
        }
        if let disk = diskReader.read() {
            self.disk = disk
            diskReadHistory.append(disk.readPerSecond)
            diskWriteHistory.append(disk.writePerSecond)
            diskScale.add(max(disk.readPerSecond, disk.writePerSecond))
        }
        sampleTemperatures()
        appMemoryFootprint = SystemInfoReader.appMemoryFootprint()
        uptime = SystemInfoReader.uptime
        thermalState = ProcessInfo.processInfo.thermalState
    }

    private func sampleTemperatures() {
        let sensors = activeSensors
        guard !sensors.isEmpty else { return }
        let now = ContinuousClock.now
        if let lastTemperatureRead, now - lastTemperatureRead < Self.temperatureInterval { return }
        lastTemperatureRead = now

        let readings = temperatureReader.read(sensors)
        temperatures = readings
        for (sensor, value) in readings {
            temperatureHistories[sensor, default: History<Double>(capacity: Self.historyLength)].append(value)
        }
    }
}
