import Foundation
import LookoutCore
import Observation

/// Samples every system metric on one shared timer and keeps a short history for graphs.
/// Runs only between `start()` and `stop()`, so a closed window costs no CPU.
@MainActor
@Observable
final class SystemMonitor {
    static let historyLength = 60

    private(set) var cpu = CPUUsage.zero
    private(set) var memory: MemoryUsage?
    private(set) var network = NetworkThroughput.zero
    private(set) var disk: DiskUsage?
    private(set) var appMemoryFootprint: UInt64?
    private(set) var uptime: TimeInterval = SystemInfoReader.uptime
    private(set) var thermalState = ProcessInfo.processInfo.thermalState

    private(set) var cpuHistory = History<Double>(capacity: historyLength)
    private(set) var memoryHistory = History<Double>(capacity: historyLength)
    private(set) var downloadHistory = History<Double>(capacity: historyLength)
    private(set) var uploadHistory = History<Double>(capacity: historyLength)
    private(set) var diskReadHistory = History<Double>(capacity: historyLength)
    private(set) var diskWriteHistory = History<Double>(capacity: historyLength)

    let info = SystemInfoReader.read()

    /// Time between samples. Takes effect from the next sample.
    @ObservationIgnored var interval: Duration = .seconds(1)

    @ObservationIgnored private let cpuReader = CPUReader()
    @ObservationIgnored private let memoryReader = MemoryReader()
    @ObservationIgnored private let networkReader = NetworkReader()
    @ObservationIgnored private let diskReader = DiskReader()
    @ObservationIgnored private var samplingTask: Task<Void, Never>?

    var isRunning: Bool { samplingTask != nil }

    func start() {
        guard samplingTask == nil else { return }
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.sample()
                try? await Task.sleep(for: self.interval, tolerance: .milliseconds(250))
            }
        }
    }

    func stop() {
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
        appMemoryFootprint = SystemInfoReader.appMemoryFootprint()
        uptime = SystemInfoReader.uptime
        thermalState = ProcessInfo.processInfo.thermalState
    }
}
