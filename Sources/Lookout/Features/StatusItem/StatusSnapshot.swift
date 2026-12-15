import LookoutCore

/// Values the menu bar item draws, copied out of the monitor so drawing never touches live state.
/// Equatable, so the item is redrawn only when something visible changed.
struct StatusSnapshot: Equatable, Sendable {
    static let historyBars = 8

    var cpuTotal: Double = 0
    var cpuUser: Double = 0
    var cpuSystem: Double = 0
    var cpuHistory: [Double] = []
    var memoryUsed: Double = 0
    var memoryApp: Double = 0
    var memoryWired: Double = 0
    var memoryCompressed: Double = 0
    var download: Double = 0
    var upload: Double = 0
    var diskUsed: Double = 0

    @MainActor
    init(monitor: SystemMonitor) {
        cpuTotal = monitor.cpu.total
        cpuUser = monitor.cpu.user
        cpuSystem = monitor.cpu.system
        cpuHistory = Array(monitor.cpuHistory.values.suffix(Self.historyBars))

        if let memory = monitor.memory, memory.total > 0 {
            let total = Double(memory.total)
            memoryUsed = memory.usedFraction
            memoryApp = Double(memory.app) / total
            memoryWired = Double(memory.wired) / total
            memoryCompressed = Double(memory.compressed) / total
        }

        download = monitor.network.downloadPerSecond
        upload = monitor.network.uploadPerSecond
        diskUsed = monitor.disk?.usedFraction ?? 0
    }
}
