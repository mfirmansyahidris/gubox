/// Hardware and OS facts that do not change while the app runs.
public struct SystemInfo: Sendable, Equatable {
    public var chip: String
    public var modelIdentifier: String
    public var performanceCores: Int
    public var efficiencyCores: Int
    public var logicalCores: Int
    public var physicalMemory: UInt64
    public var osVersion: String

    public init(
        chip: String,
        modelIdentifier: String,
        performanceCores: Int,
        efficiencyCores: Int,
        logicalCores: Int,
        physicalMemory: UInt64,
        osVersion: String
    ) {
        self.chip = chip
        self.modelIdentifier = modelIdentifier
        self.performanceCores = performanceCores
        self.efficiencyCores = efficiencyCores
        self.logicalCores = logicalCores
        self.physicalMemory = physicalMemory
        self.osVersion = osVersion
    }
}
