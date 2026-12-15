import Foundation
import LookoutCore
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
    public private(set) var downloadHistory = History<Double>(capacity: historyLength)
    public private(set) var uploadHistory = History<Double>(capacity: historyLength)
    public private(set) var diskReadHistory = History<Double>(capacity: historyLength)
    public private(set) var diskWriteHistory = History<Double>(capacity: historyLength)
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
    @ObservationIgnored private lazy var temperatureReader = TemperatureReader()
    @ObservationIgnored private var lastTemperatureRead: ContinuousClock.Instant?

    /// Sensor groups to read. Empty (the default) costs nothing.
    @ObservationIgnored public var temperatureSensors: Set<TemperatureSensor> = [] {
        didSet {
            guard temperatureSensors != oldValue else { return }
            lastTemperatureRead = nil
            temperatures = temperatures.filter { temperatureSensors.contains($0.key) }
            temperatureHistories = temperatureHistories.filter { temperatureSensors.contains($0.key) }
        }
    }

    /// Reading every sensor costs about 1 ms each, so temperatures are read at most this often.
    private static let temperatureInterval: Duration = .seconds(3)

    public init() {}

    public var isRunning: Bool { samplingTask != nil }

    public func start() {
        guard samplingTask == nil else { return }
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
    }

    private func sample() {
        if let cpu = cpuReader.read() {
            self.cpu = cpu
            cpuHistory.append(cpu.total)
        }
        if let memory = memoryReader.read() {
            self.memory = memory
            memoryHistory.append(memory.usedFraction)
        }
        if let network = networkReader.read() {
            self.network = network
            downloadHistory.append(network.downloadPerSecond)
            uploadHistory.append(network.uploadPerSecond)
        }
        if let disk = diskReader.read() {
            self.disk = disk
            diskReadHistory.append(disk.readPerSecond)
            diskWriteHistory.append(disk.writePerSecond)
        }
        sampleTemperatures()
        appMemoryFootprint = SystemInfoReader.appMemoryFootprint()
        uptime = SystemInfoReader.uptime
        thermalState = ProcessInfo.processInfo.thermalState
    }

    private func sampleTemperatures() {
        guard !temperatureSensors.isEmpty else { return }
        let now = ContinuousClock.now
        if let lastTemperatureRead, now - lastTemperatureRead < Self.temperatureInterval { return }
        lastTemperatureRead = now

        let readings = temperatureReader.read(temperatureSensors)
        temperatures = readings
        for (sensor, value) in readings {
            temperatureHistories[sensor, default: History<Double>(capacity: Self.historyLength)].append(value)
        }
    }
}
